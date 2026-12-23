"""Regresiones del agregador y del servidor local, sin conexiones de red."""

import gzip
import json
import unittest
from http.client import HTTPMessage
from io import BytesIO
from unittest.mock import Mock, patch

from backend import catalog, server


SMART = "SmartRecruiters"
SPE = catalog.colombia.SOURCE
GREENHOUSE = "https://job-boards.greenhouse.io/clara/jobs/4567"
LEVER = "https://jobs.lever.co/aleph/00000000-0000-4000-9000-000000000001"


def vacancy(code="1", **changes):
    return {
        "title": "Técnico de redes",
        "company": "Compañía del Sur",
        "location": "Medellín",
        "published": "2026-07-15",
        "url": f"https://jobs.smartrecruiters.com/SGS/{code}",
        **changes,
    }


def spe(code="123", **changes):
    return vacancy(**{
        "publisher": "Magneto",
        "url": f"https://www.magneto365.com/co/empleos/auxiliar-{code}",
        "evidence": f"Figura en el SPE con código {code}, cupos y cierre el 22/07/2026.",
        "expires": "2026-07-22",
        "company": "Empresa no informada",
        **changes,
    })


class FixedDateTest(unittest.TestCase):
    def setUp(self):
        date = patch("backend.catalog.today", return_value="2026-07-20")
        clock = patch("backend.catalog.time.time", return_value=(
            catalog.datetime(2026, 7, 20, 14, tzinfo=catalog.CO).timestamp()))
        self.today = date.start()
        self.clock = clock.start()
        # Ventanas cortas para probar los límites con fechas cercanas.
        for name in ("DAYS", "BOARD_DAYS"):
            days = patch.object(catalog, name, 7)
            days.start()
            self.addCleanup(days.stop)
        self.addCleanup(date.stop)
        self.addCleanup(clock.stop)


class FetchTest(unittest.TestCase):
    @patch("backend.catalog.build_opener")
    def test_rejects_unexpected_origin_or_unverified_tls_before_io(self, opener):
        for url in (
            None, "http://api.lever.co/", "https://api.lever.co.example/",
            "https://otro@api.lever.co/", "https://api.lever.co:8080/",
            "https://api.lever.co/\n", "https://[", "https://api.lever.co/\\",
        ):
            with self.subTest(url=url), self.assertRaises(ValueError):
                catalog.fetch(url)
        with self.assertRaises(ValueError):
            catalog.fetch("https://api.lever.co/", context=Mock(check_hostname=False))
        opener.assert_not_called()

    @patch("backend.catalog.MAX_BYTES", 4)
    @patch("backend.catalog.build_opener")
    def test_fetch_limits_response_and_does_not_follow_redirects(self, opener):
        opener.return_value.open.return_value = BytesIO(b"1234")
        self.assertEqual(catalog.fetch("https://api.lever.co/"), b"1234")
        self.assertIsInstance(opener.call_args.args[0], catalog.NoRedirects)
        self.assertIsNone(opener.call_args.args[0].redirect_request())
        opener.return_value.open.return_value = BytesIO(b"12345")
        with self.assertRaises(ValueError):
            catalog.fetch("https://api.lever.co/")


class ListingsTest(FixedDateTest):
    def test_omit_only_anonymous_empty_listings(self):
        base = spe(title="Abogado", location="Colombia", company="Empresa confidencial",
                   salaryLabel="A convenir", description="Consulta las funciones y los requisitos completos en el portal.")
        self.assertEqual(catalog.prepare(SPE, [base]), [])
        for field, value in (("company", "Bufete SAS"), ("salaryLabel", "Mayor de $4.000.000"),
                             ("contract", "Indefinido"), ("location", "Cali"), ("mode", "Remoto"),
                             ("description", "Litigios laborales"), ("experience", "2 años")):
            with self.subTest(field=field):
                self.assertTrue(catalog.prepare(SPE, [{**base, field: value}]))


    def test_filters_invalid_entries_without_losing_good_rows(self):
        rows = [
            None, {}, vacancy(title=""), vacancy(company="   "), vacancy(location=None),
            vacancy(url="https://otro.example/empleo"), vacancy(published=None),
            vacancy(expires="fecha incorrecta"), vacancy(salaryMin=True, currency="COP"),
            vacancy(salaryMin=-1, currency="COP"), vacancy(salaryMin=2, salaryMax=1, currency="COP"),
            vacancy(salaryMin=1, currency="USD"), vacancy(salaryMax=2000000),
            vacancy(source="otro", extra="omitido", description="A" * 6500,
                    salaryMin=1500000, salaryMax=2000000, currency="COP"),
        ]
        item, = catalog.prepare(SMART, rows)
        self.assertEqual(item["source"], SMART)
        self.assertEqual(item["publisher"], SMART)
        self.assertRegex(item["id"], r"^[0-9a-f]{24}$")
        self.assertEqual(len(item["description"]), 6000)
        self.assertEqual(item["salaryMax"], 2000000)
        self.assertTrue({"extra", "expires"}.isdisjoint(item))

    def test_requires_the_declared_publisher_and_canonical_job_link(self):
        for source, url in ((SMART, vacancy()["url"]), ("Lever", LEVER), ("Greenhouse", GREENHOUSE)):
            with self.subTest(source=source):
                item, = catalog.prepare(source, [vacancy(url=url)])
                self.assertIn(source, item["evidence"])
                self.assertIn(url.split("/")[-1], item["evidence"])
                for invalid in (url + "?otra=1", url + "/..", url.replace("https:", "http:"),
                                url.replace(url.split("/")[3], "desconocida")):
                    self.assertFalse(catalog.prepare(source, [vacancy(url=invalid)]))
        self.assertFalse(catalog.prepare(SMART, [vacancy(url=GREENHOUSE)]))
        self.assertFalse(catalog.prepare("Lever", [vacancy(url=LEVER, publisher="LinkedIn")]))
        original = spe()
        item, = catalog.prepare(SPE, [original, original])
        self.assertEqual(item["evidence"], original["evidence"])
        for override in ({"publisher": "Computrabajo"}, {"evidence": ""}, {"expires": None},
                         {"url": original["url"] + "?otro=1"}, {"url": LEVER}):
            self.assertFalse(catalog.prepare(SPE, [spe(**override)]))

    def test_seven_colombian_dates_inclusive_and_strict_timestamps(self):
        accepted = [
            vacancy("1", published="2026-07-14"),
            vacancy("2", published="2026-07-20", expires="2026-07-20"),
            vacancy("3", published="2026-07-14T05:00:00.000Z"),
            vacancy("4", published="2026-07-20T03:59:59+00:00"),
            vacancy("5", published="2026-07-20T14:00:00-05:00"),
        ]
        rows = catalog.prepare(SMART, accepted)
        self.assertEqual([j["published"] for j in rows], [
            "2026-07-14", "2026-07-20", "2026-07-14", "2026-07-19", "2026-07-20"])
        for bad in ("2026-07-13", "2026-07-21", "2026-07-14mal", "2026-07-32",
                    "2026-07-14T04:59:59Z", "2026-07-20T19:00:01Z", None, 42):
            with self.subTest(value=bad):
                self.assertFalse(catalog.prepare(SMART, [vacancy(published=bad)]))
        for end in ("2026-07-19", "2026-07-20T18:59:59Z", "2026-07-20T19:00:00Z"):
            self.assertFalse(catalog.prepare(SMART, [vacancy(expires=end)]))

    def test_expiry_is_checked_again_between_updates(self):
        rows = catalog.prepare(SMART, [
            vacancy("1", published="2026-07-14"),
            vacancy("2", expires="2026-07-20T19:00:05Z"),
            vacancy("3", expires="2026-07-20"),
        ])
        self.assertEqual(len(catalog.combine(rows)), 3)
        self.clock.return_value += 6
        self.assertEqual(len(catalog.combine(rows)), 2)
        self.today.return_value = "2026-07-21"
        self.assertFalse(catalog.combine(rows))

    def test_filters_solicitations_and_pools_without_blocking_real_roles(self):
        for title in ("Trabajo fácil vía Telegram", "Banco de hojas de vida", "Talent pool",
                      "Vacante de prueba", "Bolsa de empleo Medellín", "555 123", "Open application",
                      "Postulación espontánea", "Gana dinero fácil"):
            with self.subTest(title=title):
                self.assertFalse(catalog.prepare(SMART, [vacancy(title=title)]))
        self.assertFalse(catalog.prepare(SMART, [vacancy(description="Consigna dinero para aplicar")]))
        valid = catalog.prepare(SMART, [
            vacancy("1", title="  lider    de publicidad  "), vacancy("2", title="Corredor de bolsa"),
        ])
        self.assertEqual([row["title"] for row in valid], ["Líder de publicidad", "Corredor de bolsa"])

    def test_search_ignores_accents_excludes_expired_prioritizes_titles(self):
        items = catalog.prepare(SMART, [
            vacancy("1", title="Auxiliar", description="Técnico redes", published="2026-07-19"),
            vacancy("2", expires="2026-07-20"),
            vacancy("3", expires="2026-07-19"),
            vacancy("4", location="Cali"),
            vacancy("5", title="Técnico de laboratorio"),
        ])
        results = catalog.combine(items, "TECNICO redes", "medellin")
        self.assertEqual([job["id"] for job in results], [items[1]["id"], items[0]["id"]])
        self.assertEqual(len(catalog.combine(items, "compania")), 4)

    def test_ranking_accounts_for_recent_clear_conditions_and_variety(self):
        items = catalog.prepare(SMART, [
            vacancy("1", title="Analista sin salario"),
            vacancy("2", title="Analista de costos", salaryMin=2000000, currency="COP"),
            vacancy("3", title="Analista de compras", salaryMin=3000000, currency="COP", mode="Remoto"),
            vacancy("4", title="Analista", published="2026-07-14"),
            vacancy("5", title="Analista de cartera", published="2026-07-16"),
        ])
        items.extend(catalog.prepare("Lever", [vacancy(url=LEVER, title="Analista comercial")]))
        result = catalog.combine(items, "analista")
        self.assertEqual([row["title"] for row in result], [
            "Analista", "Analista de cartera", "Analista comercial",
            "Analista de compras", "Analista de costos", "Analista sin salario"])
        self.assertTrue(all("applicants" not in row for row in result))

    def test_deduplicates_urls_and_groups_sources_without_changing_originals(self):
        a = catalog.prepare(SMART, [vacancy()])
        b = catalog.prepare("Greenhouse", [vacancy(url=GREENHOUSE, title="TECNICO DE REDES")])
        result, = catalog.combine(a + a + b)
        self.assertEqual([link["source"] for link in result["links"]], [SMART, "Greenhouse"])
        self.assertNotIn("links", a[0])

    def test_no_grouping_anonymous_employers_or_conflicting_conditions(self):
        for fields in ({"company": "Empresa no informada"}, {"company": "Confidencial"}):
            with self.subTest(fields=fields):
                a = catalog.prepare(SMART, [vacancy(**fields)])
                b = catalog.prepare("Lever", [vacancy(url=LEVER, **fields)])
                self.assertEqual(len(catalog.combine(a + b)), 2)
        a = catalog.prepare(SMART, [vacancy(mode="Remoto")])
        b = catalog.prepare("Lever", [vacancy(url=LEVER, mode="Presencial")])
        self.assertEqual(len(catalog.combine(a + b)), 2)


class CacheTest(unittest.TestCase):
    @patch("backend.catalog.time.monotonic", return_value=0)
    def test_ttl_and_shared_request_budget(self, clock):
        cache = catalog.Cache()
        read = Mock(return_value="resultado")
        for index in range(30):
            cache.load(index, read)
        with self.assertRaises(catalog.Busy):
            cache.load("otra", read)
        self.assertEqual(cache.load(1, read), "resultado")
        self.assertEqual(read.call_count, 30)
        clock.return_value = 61
        cache.load("otra", read)
        clock.return_value = 601
        cache.load(1, read)
        self.assertEqual(read.call_count, 32)

    def test_failed_reads_release_capacity_and_are_not_cached(self):
        cache = catalog.Cache()
        read = Mock(side_effect=[TimeoutError()] * 4 + ["éxito"])
        for _ in range(4):
            with self.assertRaises(TimeoutError):
                cache.load("consulta", read)
        self.assertEqual(cache.load("consulta", read), "éxito")


class CatalogTest(FixedDateTest):
    def setUp(self):
        super().setUp()
        self.catalog = catalog.Catalog()
        self.source = "SmartRecruiters"

    @patch("builtins.print")
    def test_source_states_on_failure_recovery_and_expiration(self, _):
        class Partial(list):
            failed = ("Sede A",)

        provider = Mock(side_effect=[TimeoutError(), Partial([vacancy()]),
                                     TimeoutError(), [vacancy()], [vacancy(published="2024-07-19")]])
        with patch.dict(catalog.SOURCES, {self.source: provider}):
            for status, count in (("error", 0), ("partial", 1), ("error", 0), ("ok", 1)):
                self.catalog.update(self.source)
                data = self.catalog.search()
                source = next(s for s in data["sources"] if s["name"] == self.source)
                self.assertEqual(source["status"], status)
                self.assertEqual(len(data["jobs"]), count)
            self.assertEqual([e["status"] for e in self.catalog.journal[self.source]],
                             ["error", "partial", "error", "ok"])
            self.clock.return_value += 3601
            self.assertFalse(self.catalog.search()["jobs"])
            self.catalog.update(self.source)
            self.assertEqual(self.catalog.sources[self.source][2], "ok")
            self.assertFalse(self.catalog.search()["jobs"])

    @patch("backend.catalog.colombia.search")
    def test_national_page_can_advance_without_terms_or_extra_calls(self, search):
        search.side_effect = [[spe("2")], [spe("3", published="2026-07-01")]]
        first = self.catalog.search()
        self.assertTrue(first["more"])
        search.assert_not_called()
        second = self.catalog.search(page=2)
        search.assert_called_once_with(catalog.fetch, "", "", 2)
        self.assertEqual(second["jobs"][0]["url"], spe("2")["url"])
        self.assertTrue(second["more"])
        third = self.catalog.search(page=3)
        self.assertFalse(third["more"])
        self.assertFalse(third["jobs"])
        for page in (0, 21, True):
            with self.assertRaises(ValueError):
                self.catalog.search(page=page)
        self.assertEqual(search.call_count, 2)

    @patch("builtins.print")
    @patch("backend.catalog.colombia.search")
    def test_failed_refresh_does_not_reuse_previous_search_entries(self, search, _):
        search.side_effect = [[spe()], TimeoutError()]
        provider = Mock(side_effect=[[spe()], TimeoutError()])
        with patch.dict(catalog.SOURCES, {SPE: provider}):
            self.catalog.update(SPE)
            self.assertEqual(len(self.catalog.search("técnico")["jobs"]), 1)
            self.catalog.update(SPE)
            response = self.catalog.search("técnico")
            self.assertFalse(response["jobs"])
            self.assertTrue(response["warning"])
            self.assertFalse(response["more"])
        self.assertEqual(search.call_count, 2)

    @patch("backend.catalog.colombia.search")
    def test_does_not_skip_a_failed_page_and_allows_retry(self, search):
        search.side_effect = [TimeoutError(), [spe("10")]]
        failed = self.catalog.search("redes", page=2)
        self.assertTrue(failed["more"])
        self.assertTrue(failed["warning"])
        retried = self.catalog.search("redes", page=2)
        self.assertIsNone(retried["warning"])
        self.assertEqual(len(retried["jobs"]), 1)

    def test_journal_is_bounded_and_retains_only_refresh_metadata(self):
        with patch.dict(catalog.SOURCES, {SMART: Mock(return_value=[vacancy()])}):
            for _ in range(20):
                self.catalog.update(SMART)
        entries = self.catalog.journal[SMART]
        self.assertEqual(len(entries), 12)
        self.assertTrue(all(set(e) == {"updated", "status", "count"} for e in entries))

    @patch("backend.catalog.colombia.search")
    def test_first_page_includes_local_jobs_and_each_page_has_its_own_cache(self, search):
        self.catalog.sources[self.source] = (
            catalog.prepare(self.source, [vacancy("7")]), catalog.time.time(), "ok")
        search.side_effect = [
            [spe("1", title="Instalador")],
            [spe("2", title="Cableado")],
        ]
        first = self.catalog.search("Redes", "Medellín")
        self.assertEqual(len(first["jobs"]), 2)
        second = self.catalog.search("Redes", "Medellín", 2)
        self.assertEqual([job["title"] for job in second["jobs"]], ["Cableado"])
        self.catalog.search("redes", "medellín", 2)
        self.assertEqual(search.call_count, 2)
        search.assert_called_with(catalog.fetch, "Redes", "Medellín", 2)

    @patch("backend.catalog.colombia.search")
    def test_city_aliases_and_page_limits(self, search):
        search.return_value = [spe(location="Bogotá")]
        self.catalog.search(city="Colombia")
        search.assert_not_called()
        response = self.catalog.search(city="Bogota, D.C.")
        search.assert_called_once_with(catalog.fetch, "", "Bogotá", 1)
        self.assertEqual(len(response["jobs"]), 1)
        self.assertTrue(response["more"])
        self.assertFalse(self.catalog.search(city="Bogotá", page=20)["more"])
        search.return_value = []
        self.assertFalse(self.catalog.search(city="Bogotá", page=2)["more"])

    @patch("backend.catalog.colombia.search", side_effect=TimeoutError())
    def test_search_timeout_keeps_current_national_snapshot(self, _):
        self.catalog.sources[SPE] = (catalog.prepare(SPE, [spe()]), catalog.time.time(), "ok")
        result = self.catalog.search("redes")
        self.assertTrue(result["warning"])
        self.assertEqual(result["total"], 1)

    @patch("backend.catalog.colombia.search")
    def test_provider_failures_warn_instead_of_reporting_an_empty_search(self, search):
        self.catalog.sources[self.source] = (
            catalog.prepare(self.source, [vacancy()]), catalog.time.time(), "ok")
        for exc in (catalog.Busy(), TimeoutError()):
            search.side_effect = exc
            response = self.catalog.search("redes")
            self.assertTrue(response["warning"])
            self.assertEqual(len(response["jobs"]), 1)

    @patch("backend.catalog.portales.smart_detail", return_value={"description": "Descripción"})
    def test_details_only_for_catalog_ids_and_cached(self, details):
        url = "https://jobs.smartrecruiters.com/SGS/123"
        job, = catalog.prepare(self.source, [vacancy(url=url)])
        self.catalog.sources[self.source] = ([job], catalog.time.time(), "ok")
        with self.assertRaises(KeyError):
            self.catalog.detail("0" * 24)
        details.assert_not_called()
        for _ in range(2):
            self.assertEqual(self.catalog.detail(job["id"]), {"description": "Descripción"})
        details.assert_called_once_with(catalog.fetch, job["url"])


    @patch("backend.catalog.portales.smart_detail")
    def test_closed_details_are_removed_and_never_fetched_for_stale_items(self, detail):
        detail.side_effect = ValueError("Cerrada")
        jobs = catalog.prepare(SMART, [vacancy("1"), vacancy("2")])
        self.catalog.sources[SMART] = jobs, catalog.time.time(), "ok"
        with self.assertRaises(KeyError):
            self.catalog.detail(jobs[0]["id"])
        self.assertEqual(len(self.catalog.search()["jobs"]), 1)
        self.clock.return_value += 3600
        with self.assertRaises(KeyError):
            self.catalog.detail(jobs[1]["id"])
        detail.assert_called_once()

    @patch("backend.catalog.portales.smart_detail")
    def test_valid_detail_updates_salary_without_an_extra_request(self, detail):
        detail.return_value = {"description": "Funciones", "currency": "COP",
                               "salaryMin": 2300000, "salaryMax": 2800000}
        job, = catalog.prepare(SMART, [vacancy()])
        self.catalog.sources[SMART] = [job], catalog.time.time(), "ok"
        self.catalog.detail(job["id"])
        result, = self.catalog.search()["jobs"]
        self.assertEqual(result["salaryMin"], 2300000)
        detail.assert_called_once()


class ServerTest(unittest.TestCase):
    def test_normalizes_keywords_and_decodes_query(self):
        self.assertEqual(server.parameters(""), ("", "", 1))
        self.assertEqual(server.parameters("q&city&page=1"), ("", "", 1))
        self.assertEqual(server.parameters("q=Enfermera&city&page=1"), ("Enfermera", "", 1))
        self.assertEqual(server.parameters("city=Medell%C3%ADn&q=+Dev++C%2B%2B&page=2"),
                         ("Dev C++", "Medellín", 2))

    def test_rejects_unsupported_query_formats(self):
        for value in ("q=a&q=b", "q=&q=a", "q=%FF", "q=abc%00", "x=a", "x=",
                      "q=" + "x" * 201, "city=" + "y" * 61, "page=0", "page=-1",
                      "page=abc", "page=21", "page=1&page=2"):
            with self.subTest(value=value), self.assertRaises(ValueError):
                server.parameters(value)

    def setUp(self):
        self.handler = server.Handler.__new__(server.Handler)
        self.handler.server = Mock()
        self.handler.send_response = Mock()
        self.handler.send_header = Mock()
        self.handler.end_headers = Mock()
        self.handler.wfile = BytesIO()
        self.handler.headers = HTTPMessage()
        self.handler.headers["Host"] = "127.0.0.1:8090"
        self.handler.command = "GET"
        self.handler.path = "/api/jobs"

    def test_json_privacy_headers_and_gzip(self):
        data = {"jobs": ["vacante" * 500]}
        self.handler.server.catalog.search.return_value = data
        self.handler.headers["Accept-Encoding"] = "gzip"
        self.handler.do_GET()
        headers = dict(call.args for call in self.handler.send_header.call_args_list)
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertEqual(headers["Referrer-Policy"], "no-referrer")
        self.assertEqual(headers["X-Content-Type-Options"], "nosniff")
        self.assertIn("frame-ancestors 'none'", headers["Content-Security-Policy"])
        self.assertEqual(headers["Content-Encoding"], "gzip")
        self.assertEqual(json.loads(gzip.decompress(self.handler.wfile.getvalue())), data)

    def test_cross_site_requests_never_trigger_search(self):
        self.handler.headers["Sec-Fetch-Site"] = "cross-site"
        self.handler.do_GET()
        self.handler.send_response.assert_called_once_with(403)
        self.handler.server.catalog.search.assert_not_called()

    def test_recognizes_the_detail_route_only_with_a_catalog_identifier(self):
        self.handler.path = "/api/detail/incorrecto"
        self.handler.do_GET()
        self.handler.send_response.assert_called_with(404)
        self.handler.server.catalog.detail.assert_not_called()
        self.handler.path = "/api/detail/" + "a" * 24
        self.handler.server.catalog.detail.return_value = {"description": "Funciones"}
        self.handler.do_GET()
        self.handler.server.catalog.detail.assert_called_once_with("a" * 24)
        self.handler.send_response.assert_called_with(200)

    def test_head_has_no_response_body(self):
        self.handler.command = "HEAD"
        self.handler.server.catalog.search.return_value = {"jobs": []}
        self.handler.do_HEAD()
        self.handler.send_response.assert_called_once_with(200)
        self.assertEqual(self.handler.wfile.getvalue(), b"")

    def test_errors_do_not_disclose_exception_text(self):
        for error, status in ((catalog.Busy, 429), (KeyError, 404),
                              (ValueError, 400), (RuntimeError, 502)):
            with self.subTest(error=error):
                self.handler.server.catalog.search.side_effect = error("interno")
                self.handler.wfile = BytesIO()
                self.handler.do_GET()
                self.handler.send_response.assert_called_with(status)
                self.assertEqual(json.loads(self.handler.wfile.getvalue()), {})

"""Pruebas locales del formato del Buscador Único de Empleo."""
from datetime import date
import hashlib
import json
from pathlib import Path
import ssl
import unittest
from urllib.parse import parse_qs, quote, urlsplit

from backend.providers import colombia as spe


def record(**overrides):
    return {
        "CODIGO_VACANTE": "12345",
        "CANTIDAD_VACANTES": 1,
        "TITULO_VACANTE": "PL-Auxiliar contable",
        "MUNICIPIO": "BOGOTÁ, D.C.",
        "TIPO_CONTRATO": "Término indefinido",
        "FECHA_PUBLICACION": "2000-01-02T00:00:00.000Z",
        "FECHA_VENCIMIENTO": "2099-01-10T00:00:00.000Z",
        "TELETRABAJO": 1,
        "RANGO_SALARIAL": "$1.500.001 - $2.000.000",
        "MESES_EXPERIENCIA_CARGO": 24,
        "NIVEL_ESTUDIOS": "Tecnólogico",
        "DESCRIPCION_VACANTE": "Texto privado que no debe aparecer",
        "DETALLES_PRESTADOR": [
            {"NOMBRE_PRESTADOR": "MAGNETO GLOBAL S.A.S.",
             "URL_DETALLE_VACANTE": "https://www.magneto365.com/co/empleos/cargo-12345?utm_source=spe"}
        ],
        **overrides,
    }


class ColombiaTests(unittest.TestCase):
    def test_tls_checks_full_chain_and_host(self):
        context = spe.tls_context()
        self.assertTrue(context.check_hostname)
        self.assertEqual(context.verify_mode, ssl.CERT_REQUIRED)
        self.assertFalse(context.verify_flags & getattr(ssl, "VERIFY_X509_PARTIAL_CHAIN", 0))
        path = Path(spe.__file__).with_name("geotrust-g1.pem")
        digest = hashlib.sha256(ssl.PEM_cert_to_DER_cert(path.read_text())).hexdigest()
        self.assertEqual(digest, "c06e307f7cfc1d32fa72a4c033c87b90019af216f0775d64978a2eca6c8a230e")

    def test_facts_without_copying_description(self):
        job = spe._job(record(), date(2026, 5, 4))
        self.assertEqual(job["publisher"], "Magneto")
        self.assertEqual(job["url"], "https://www.magneto365.com/co/empleos/cargo-12345")
        self.assertIn("12345", job["evidence"])
        self.assertIn("10/01/2099", job["evidence"])
        self.assertEqual(job["title"], "Auxiliar contable")
        self.assertEqual(job["location"], "Bogotá")
        self.assertEqual(job["contract"], "Indefinido")
        self.assertEqual(job["mode"], "Remoto")
        self.assertEqual(job["experience"], "2 años")
        self.assertEqual(job["education"], "Tecnológico")
        self.assertEqual([job["salaryMin"], job["salaryMax"], job["currency"]], [1500001, 2000000, "COP"])
        self.assertNotIn("Texto privado", job["description"])
        self.assertNotIn(job["education"], job["description"])

    def test_no_inferred_employer_pay_or_mode(self):
        row = record(TELETRABAJO=0, RANGO_SALARIAL="A Convenir", MESES_EXPERIENCIA_CARGO=720)
        job = spe._job(row, date(2026, 5, 4))
        self.assertNotIn("salaryMin", job)
        self.assertEqual(job["salaryLabel"], "A convenir")
        self.assertEqual(job["company"], "Empresa no informada")
        self.assertNotIn("mode", job)
        self.assertFalse(job["experience"])

    def test_dates_are_inclusive(self):
        self.assertIsNone(spe._job(record(), date(2000, 1, 1)))
        self.assertIsNotNone(spe._job(record(), date(2099, 1, 10)))
        self.assertIsNone(spe._job(record(), date(2099, 1, 11)))
        self.assertIsNone(spe._job(record(FECHA_VENCIMIENTO=None), date(2026, 1, 1)))
        self.assertIsNone(spe._job(record(FECHA_VENCIMIENTO="2099-01-10invalid"), date(2026, 1, 1)))
        self.assertIsNone(spe._job(record(FECHA_PUBLICACION="2026-02-31"), date(2026, 5, 1)))

    def test_excludes_missing_codes_no_openings_and_explicit_advertising(self):
        for override in (
            {"CODIGO_VACANTE": None},
            {"CODIGO_VACANTE": "12345#"},
            {"CANTIDAD_VACANTES": 0},
            {"CANTIDAD_VACANTES": True},
            {"CANTIDAD_VACANTES": -2},
            {"CANTIDAD_VACANTES": None},
            {"TITULO_VACANTE": "OFERTA DE PRUEBA"},
            {"TITULO_VACANTE": "Curso gratuito de programación"},
            {"DESCRIPCION_VACANTE": "¡Compra ahora con descuento especial!"},
            {"DESCRIPCION_VACANTE": "Esta es una vacante cerrada por la empresa"},
            {"DESCRIPCION_VACANTE": ""},
        ):
            with self.subTest(override=override):
                self.assertIsNone(spe._job(record(**override), date(2026, 1, 1)))
        role = record(TITULO_VACANTE="Analista de publicidad digital")
        self.assertIsNotNone(spe._job(role, date(2026, 1, 1)))

    def test_individual_detail_and_code_are_checked_for_each_provider(self):
        official = "https://personas.serviciodeempleo.gov.co/detalle_oferta.aspx?sede_id=24&proceso_id=53&dep_id=13"
        ct = "https://co.computrabajo.com/ofertas-de-trabajo/oferta-de-trabajo-de-asesor-" + "BC43" * 8
        for name, url, code, expected in (
            ("Caja", official, "24-53", spe.SOURCE),
            ("Caja", official, "24-52", None),
            ("Caja", official + "&sede_id=25", "24-53", None),
            ("COMPUTRABAJO", ct, "12345", "Computrabajo"),
            ("COMPUTRABAJO", ct[:-1], "12345", None),
            ("Otro prestador", ct, "12345", None),
            ("", ct, "12345", None),
            ("MAGNETO GLOBAL S.A.S.", "https://www.magneto365.com/co/empleos/cargo-123", "124", None),
            ("LEADERSEARCH SAS", "https://www.elempleo.com/co/ofertas-trabajo/rol-123", "123", "elempleo.com"),
            ("LEADERSEARCH SAS", "https://www.elempleo.com/co/ofertas-trabajo/rol-123", "12", None),
        ):
            with self.subTest(name=name, url=url, code=code):
                provider = {"NOMBRE_PRESTADOR": name, "URL_DETALLE_VACANTE": url}
                item = record(CODIGO_VACANTE=code, DETALLES_PRESTADOR=[provider])
                found = spe._job(item, date(2026, 1, 1))
                self.assertEqual(found and found["publisher"], expected)

    def test_one_request_checks_the_whole_page(self):
        urls = []

        def fetch(url, context):
            urls.append(url)
            return json.dumps({"resultados": [
                record(), record(CODIGO_VACANTE="321"), record(CANTIDAD_VACANTES=0),
                record(FECHA_VENCIMIENTO="2011-01-01"), record(TITULO_VACANTE="Anuncio publicitario"),
            ]}).encode()

        jobs = spe.search(fetch, "auxiliar")
        self.assertEqual(len(urls), 1)
        self.assertEqual(len(jobs), 1)
        self.assertIn("12345", jobs[0]["evidence"])

    def test_publisher_links(self):
        target = "https://co.computrabajo.com/ofertas-de-trabajo/oferta-123"
        wrapper = "https://go.computrabajo.com/go/gom?url=" + quote(target)
        self.assertEqual(spe._apply_url(wrapper), ("Computrabajo", target))
        direct = "https://personas.serviciodeempleo.gov.co/detalle_oferta.aspx?sede_id=1&proceso_id=2&dep_id=03"
        self.assertEqual(spe._apply_url(direct), (spe.SOURCE, direct))
        accent = "https://www.elempleo.com/co/ofertas-trabajo/Técnico-20"
        self.assertEqual(spe._apply_url(accent), ("elempleo.com", accent.replace("é", "%C3%A9")))

    def test_invalid_destinations_are_discarded(self):
        for bad in (
            "javascript:alert(1)",
            "http://www.magneto365.com/co/empleos/a",
            "https://www.magneto365.com@otro.test/co/empleos/a",
            "https://www.magneto365.com/co/empleos/%2e%2e/redir",
            "https://www.magneto365.com/co/empleos/%252e%252e/redir",
            "https://www.elempleo.com/otra-ruta",
            "https://go.computrabajo.com/go/gom?url=https%3A%2F%2Fotro.test",
            "https://personas.serviciodeempleo.gov.co/detalle_oferta.aspx?sede_id=x",
            "https://co.computrabajo.com/otra-ruta",
            None,
        ):
            with self.subTest(raw=bad):
                self.assertIsNone(spe._apply_url(bad))

    def test_safe_query_and_paging(self):
        requests = []

        def fetch(url, context):
            self.assertIs(context, spe.tls_context())
            self.assertIn(urlsplit(url).hostname, spe.HOSTS)
            requests.append(parse_qs(urlsplit(url).query))
            return b'{"resultados":[]}'

        spe.search(fetch, "Enfermería & recursos", "Medellin", 2)
        spe.search(fetch, "", "Bogota")
        self.assertEqual(requests[0], {"BUSQUEDA": ["Enfermeria & recursos"], "MUNICIPIO": ["MEDELLÍN"], "page": ["2"]})
        self.assertEqual(requests[1], {"MUNICIPIO": ["BOGOTÁ, D.C."], "page": ["1"]})
        for invalid in (None, True, "1", -2, 0, 21):
            with self.assertRaises(ValueError):
                spe.search(fetch, "auxiliar", page=invalid)
        self.assertEqual(len(requests), 2)

    def test_sample_retains_working_portals_and_marks_partial_failure(self):
        def partial(url, context):
            if "COMPUTRABAJO" in url:
                raise TimeoutError()
            return json.dumps({"resultados": [record(), None]}).encode()

        jobs = spe.SOURCES[spe.SOURCE](partial)
        self.assertEqual(len(jobs), 1)
        self.assertEqual(jobs.failed, ("COMPUTRABAJO",))

    def test_outage_is_not_an_empty_result(self):
        def unavailable(url, context):
            return b'{"error":"mantenimiento"}'

        with self.assertRaises(ValueError):
            spe.SOURCES[spe.SOURCE](unavailable)
        with self.assertRaises(ValueError):
            spe.search(unavailable, "ventas")

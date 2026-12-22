"""Pruebas locales con anuncios de ejemplo, sin consultar a terceros."""

import json
import unittest
from unittest.mock import Mock
from urllib.error import HTTPError

from backend.providers.portales import SOURCES, smart_detail


def encoded(payload):
    return json.dumps(payload).encode()


SMART = {
    "id": "1234", "name": "Auxiliar de laboratorio", "active": True, "visibility": "PUBLIC",
    "company": {"identifier": "SGS", "name": "SGS"},
    "location": {"country": "co", "city": "BOGOTA", "remote": False, "hybrid": True},
    "function": {"id": "quality_assurance", "label": "Control de calidad"},
    "typeOfEmployment": {"id": "permanent"},
    "experienceLevel": {"id": "entry_level"},
    "releasedDate": "2026-12-01T00:00:00Z", "unpublishOn": "2026-12-22T00:00:00Z",
    "ref": "http://example.org/malicious", "applyUrl": "javascript:alert(1)",
}
DETAIL_URL = "https://jobs.smartrecruiters.com/SGS/1234"


class SmartRecruitersTest(unittest.TestCase):
    def test_only_public_colombian_offers_from_known_company(self):
        items = [
            SMART, None, dict(SMART, id="../secret"), dict(SMART, visibility="INTERNAL"),
            dict(SMART, location={"country": "mx"}), dict(SMART, active=False),
            dict(SMART, company={"identifier": "Unknown"}),
        ]

        def fetch(url):
            self.assertIn("destination=PUBLIC", url)
            self.assertIn("country=co", url)
            return encoded({"content": items if "/SGS/" in url else []})

        (offer,) = SOURCES["SmartRecruiters"](fetch)
        self.assertEqual(offer["url"], DETAIL_URL)
        self.assertEqual(offer["location"], "Bogotá")
        self.assertEqual(offer["mode"], "Híbrido")
        self.assertEqual(offer["category"], "Control de calidad")
        self.assertEqual(offer["experience"], "Principiante")
        self.assertEqual(offer["contract"], "Tiempo completo")
        self.assertEqual(offer["expires"], SMART["unpublishOn"])

    def test_requests_only_pages_needed(self):
        def fetch(url):
            if "/SGS/" not in url:
                return encoded({"content": []})
            offset = int(url.split("offset=")[1])
            self.assertIn(offset, [0, 100])
            items = [dict(SMART, id=str(i)) for i in range(offset, min(101, offset + 100))]
            return encoded({"content": items, "totalFound": 101})

        rows = SOURCES["SmartRecruiters"](fetch)
        self.assertEqual(len({row["url"] for row in rows}), 101)

    def test_detail_is_plain_text_and_uses_only_known_endpoint(self):
        data = dict(SMART, compensation={
            "period": "MONTHLY", "currency": "COP", "min": 2100000, "max": 2300000,
        }, jobAd={"sections": {
            "jobDescription": {"text": "<p>Atender clientes</p><script>oculto</script>"},
            "qualifications": {"text": "<b>Técnico</b> &amp; inglés"},
        }})
        fetch = Mock(return_value=encoded(data))
        detail = smart_detail(fetch, DETAIL_URL)
        fetch.assert_called_once_with("https://api.smartrecruiters.com/v1/companies/SGS/postings/1234")
        self.assertEqual((detail["salaryMin"], detail["salaryMax"], detail["currency"]), (2100000, 2300000, "COP"))
        detail = detail["description"]
        self.assertIn("Atender clientes", detail)
        self.assertIn("Técnico & inglés", detail)
        self.assertNotIn("oculto", detail)
        self.assertNotIn("<", detail)

    def test_invalid_links_do_not_trigger_a_request(self):
        fetch = Mock()
        for link in (DETAIL_URL + "?target=evil", DETAIL_URL + "/..", DETAIL_URL + "\n",
                     DETAIL_URL.replace("SGS", "Unknown"), "https://example.org/SGS/1234",
                     "https://jobs.smartrecruiters.com@example.org/SGS/1234", None):
            with self.subTest(link=link), self.assertRaises(ValueError):
                smart_detail(fetch, link)
        fetch.assert_not_called()

    def test_private_inactive_or_mismatching_listing_cannot_be_displayed(self):
        for item in (dict(SMART, visibility="INTERNAL"), dict(SMART, id="1"),
                     dict(SMART, active=False), dict(SMART, location={"country": "ar"})):
            with self.assertRaises(ValueError):
                smart_detail(lambda url: encoded(item), DETAIL_URL)


class OtherPortalTest(unittest.TestCase):
    def test_greenhouse_prefers_colombia_and_excludes_foreign_local_roles(self):
        def fetch(url):
            locations = {
                "okx": ["Remote Roles - LATAM", "Mexico City - LATAM", "Brazil"],
                "binance": ["Argentina; Colombia; Mexico; Peru", "LATAM; Colombia (Remote)", "Argentina; Peru"],
            }.get(url.split("/")[-2], [])
            return encoded({"jobs": [
                {"title": "Analista", "internal_job_id": 42, "id": n, "location": {"name": location}}
                for n, location in enumerate(locations, 1)
            ]})

        rows = SOURCES["Greenhouse"](fetch)
        self.assertCountEqual([(row["company"], row["location"]) for row in rows], [
            ("Binance", "Colombia"), ("Binance", "Colombia"), ("OKX", "Remoto · Latinoamérica"),
        ])

    def test_greenhouse_html_and_geographic_scope(self):
        item = {
            "id": 456, "internal_job_id": 42, "title": "Asesor — Hybrid",
            "location": {"name": "Lima / Perú; Bogota D.C. / DC / Colombia"},
            "absolute_url": "https://example.org/abuse",
            "content": "&lt;p&gt;Ventas&lt;/p&gt;&lt;p&gt;Comisiones&lt;/p&gt;",
            "first_published": "2026-10-01", "updated_at": "2026-12-01",
        }
        items = [
            item, dict(item, id="abc"), dict(item, internal_job_id=None),
            dict(item, location={"name": "Latin America"}, offices=[{"name": "Colombia"}]),
        ]

        def fetch(url):
            return encoded({"jobs": items if "/clara/" in url else []})

        offer, regional = SOURCES["Greenhouse"](fetch)
        self.assertEqual(regional["location"], "Remoto · Latinoamérica")
        self.assertEqual(offer["url"], "https://job-boards.greenhouse.io/clara/jobs/456")
        self.assertEqual(offer["description"], "Ventas\nComisiones")
        self.assertEqual(offer["published"], "2026-10-01")
        self.assertEqual(offer["location"], "Bogotá")
        self.assertEqual(offer["mode"], "Híbrido")

    def test_lever_keeps_colombia_and_only_monthly_cop_pay(self):
        identifier = "00000000-0000-4000-9000-000000000001"
        item = {
            "id": identifier, "country": "CO", "text": "Contador", "workplaceType": "remote",
            "categories": {"location": "Medellin, Colombia", "commitment": "Full Time"},
            "createdAt": 1735689600000, "hostedUrl": "https://example.org",
            "salaryRange": {"interval": "per-month", "currency": "COP", "min": 2500000, "max": 3500000},
        }

        def fetch(url):
            if "/caseware?" not in url:
                return encoded([])
            annual = dict(item, id=identifier[:-1] + "2", salaryRange=dict(item["salaryRange"], interval="per-year"))
            return encoded([item, annual, dict(item, country="US"), dict(item, id="../")])

        monthly, annual = SOURCES["Lever"](fetch)
        self.assertEqual(monthly["url"], "https://jobs.lever.co/caseware/" + identifier)
        self.assertEqual(monthly["location"], "Medellín")
        self.assertEqual(monthly["mode"], "Remoto")
        self.assertEqual(monthly["contract"], "Tiempo completo")
        self.assertEqual(monthly["published"], "2025-01-01T00:00:00+00:00")
        self.assertEqual(monthly["salaryMax"], 3500000)
        self.assertNotIn("salaryMax", annual)

    def test_partial_failure_is_distinct_from_zero_matches(self):
        def fetch(url):
            if "/cobre/" in url:
                raise TimeoutError()
            return encoded({"jobs": []})

        rows = SOURCES["Greenhouse"](fetch)
        self.assertEqual(rows, [])
        self.assertEqual(rows.failed, ("cobre",))

    def test_invalid_payload_cannot_be_reported_as_zero_matches(self):
        with self.assertRaises(ValueError):
            SOURCES["Lever"](lambda url: b'{"error": "not found"}')

    def test_rate_limit_stops_requests_to_provider(self):
        fetch = Mock(side_effect=HTTPError("https://api.lever.co", 429, "Rate limit", {}, None))
        with self.assertRaises(ValueError):
            SOURCES["Lever"](fetch)
        self.assertEqual(fetch.call_count, 1)


if __name__ == "__main__":
    unittest.main()

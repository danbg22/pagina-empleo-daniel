"""Empresas del exterior, barrido por departamentos y respuestas grandes."""
import json
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit

from backend import catalog
from backend.providers import colombia as spe
from backend.providers import international as intl
from backend.tests.test_colombia import record

LINK = "https://himalayas.app/companies/acme/jobs/data-analyst?utm_source=api"
JOB = {
    "title": "Junior Data Analyst", "companyName": "Acme", "applicationLink": LINK,
    "locationRestrictions": ["Colombia"], "employmentType": "Full Time", "seniority": ["Entry-level"],
    "minSalary": 1150, "maxSalary": 1220, "currency": "USD", "salaryPeriod": "monthly",
    "pubDate": 1797700000, "expiryDate": 1800000000, "parentCategories": ["Data"], "excerpt": "SQL &amp; Excel",
}


class InternationalTest(unittest.TestCase):
    def test_himalayas_fields_scope_and_noise(self):
        job = intl._himalayas_job(JOB)
        self.assertEqual(job["location"], "Remoto · Colombia")
        self.assertEqual(job["salaryLabel"], "USD 1.150 – 1.220 al mes")
        self.assertEqual(job["experience"], "Principiante")
        self.assertEqual(job["description"], "SQL & Excel")
        self.assertEqual(intl._himalayas_job({**JOB, "locationRestrictions": []})["location"], "Remoto")
        for change in ({"locationRestrictions": ["Peru"]}, {"title": "SELFIES- Japan"}, {"title": "Chat (18+)"},
                       {"applicationLink": LINK.replace("himalayas.app", "otro.app")},
                       {"applicationLink": LINK.split("?")[0]}):
            with self.subTest(change=change):
                self.assertIsNone(intl._himalayas_job({**JOB, **change}))

    def test_himalayas_stops_after_a_rate_limit_and_keeps_the_rest(self):
        calls = []

        def fetch(url):
            calls.append(url)
            if len(calls) > 3:
                raise HTTPError(url, 429, "", {}, None)
            return json.dumps({"jobs": [JOB]}).encode()

        rows = intl.SOURCES[intl.HIMALAYAS](fetch)
        self.assertEqual(len(rows), 1)
        self.assertTrue(rows.failed)
        self.assertLess(len(calls), 8)

    @patch.object(catalog, "today", return_value="2026-12-22")
    def test_catalog_accepts_them_and_marks_the_origin(self, _):
        with patch.object(catalog.time, "time", return_value=1797900000):
            job, = catalog.prepare(intl.HIMALAYAS, [intl._himalayas_job(JOB)])
            board, = catalog.prepare("Greenhouse", [dict(
                title="Analyst", company="Twilio", location="Bogotá", published="2026-10-01",
                url="https://job-boards.greenhouse.io/twilio/jobs/12")])
        self.assertEqual((job["origin"], board["origin"]), ("Internacional", "Estados Unidos"))

    def test_jobicy_requires_a_region_that_includes_colombia(self):
        item = {"jobTitle": "Support &amp; Ops", "companyName": "Acme", "jobGeo": "LATAM,  USA", "jobLevel": "Junior",
                "jobType": ["Full-Time"], "pubDate": "2026-12-21T10:44:08+00:00", "url": "https://jobicy.com/jobs/1-ops"}
        payload = {"jobs": [item, {**item, "jobGeo": "Mexico"}, {**item, "url": "https://otro.com/jobs/1-ops"}]}
        job, = intl.SOURCES[intl.JOBICY](lambda _: json.dumps(payload).encode())
        self.assertEqual((job["title"], job["location"]), ("Support & Ops", "Remoto · Latinoamérica"))


class WideTest(unittest.TestCase):
    def test_visits_every_department_and_survives_failures(self):
        seen = []

        def fetch(url, context):
            query = parse_qs(urlsplit(url).query)
            seen.append((query["DEPARTAMENTO"][0], query["page"][0]))
            if query["DEPARTAMENTO"] == ["CESAR"]:
                raise TimeoutError()
            return json.dumps({"resultados": [record()]}).encode()

        rows = spe.SOURCES[spe.WIDE](fetch)
        self.assertEqual({name for name, _ in seen}, set(spe._DEPARTMENTS))
        self.assertEqual(len(seen), len(set(seen)))
        self.assertEqual(rows.failed, ("CESAR",))
        self.assertEqual(len(rows), 1)

    def test_stops_during_an_outage(self):
        calls = []

        def fetch(url, context):
            calls.append(url)
            raise TimeoutError()

        with self.assertRaises(ValueError):
            spe.SOURCES[spe.WIDE](fetch)
        self.assertLess(len(calls), 20)

    @patch("builtins.print")
    @patch.object(catalog, "today", return_value="2026-07-20")
    def test_large_lists_travel_without_texts_and_failures_keep_the_sweep(self, *_):
        store = catalog.Catalog()
        rows = [dict(title=f"Cargo {n}", company="Empresa no informada", location="Cali", publisher="Magneto",
                     published="2026-07-19", expires="2026-08-01", evidence="Figura en el SPE.",
                     url=f"https://www.magneto365.com/co/empleos/cargo-{n}") for n in range(600)]
        with patch.dict(catalog.SOURCES, {spe.WIDE: lambda _: rows}):
            store.update(spe.WIDE)
        version = store.version()
        data = store.search()
        self.assertEqual((len(data["jobs"]), data["total"], data["version"]), (600, 600, version))
        self.assertNotIn("evidence", data["jobs"][0])
        self.assertEqual(store.detail(data["jobs"][0]["id"])["evidence"], "Figura en el SPE.")

        def broken(_):
            raise TimeoutError()

        with patch.dict(catalog.SOURCES, {spe.WIDE: broken}):
            store.update(spe.WIDE)
        self.assertEqual(store.search()["total"], 600)
        self.assertNotEqual(store.version(), version)


if __name__ == "__main__":
    unittest.main()

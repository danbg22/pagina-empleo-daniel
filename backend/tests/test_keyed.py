"""Buscadores con clave: enlaces admitidos y reparto del cupo."""
import json
import os
import time
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from backend import catalog
from backend.providers import keyed

JOB = {
    "job_title": "Ingeniero de automatización", "employer_name": "Empresa ejemplo", "job_country": "CO",
    "job_city": "Bucaramanga", "job_employment_type": "Full-time", "job_is_remote": False,
    "job_posted_at_datetime_utc": f"{catalog.today()}T00:00:00Z",
    "job_description": "Mínimo 2 años de experiencia. Manejo de PLC.",
    "job_apply_link": "https://otro.example/oferta/1",
    "apply_options": [{"apply_link": "https://co.linkedin.com/jobs/view/ingeniero-at-empresa-4123456789?utm_campaign=google"}],
}


class KeyedTest(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        for change in (patch.object(keyed, "_STATE", Path(folder.name) / "estado.json"),
                       patch.dict(os.environ, {"CAMELLO_JSEARCH_KEY": "clave-de-prueba", "CAMELLO_JOOBLE_KEY": "clave-jooble"})):
            change.start()
            self.addCleanup(change.stop)

    def google(self, *jobs):
        self.calls = []

        def fetch(url, **options):
            self.calls.append((url, options))
            return json.dumps({"data": {"jobs": list(jobs)}}).encode()
        return keyed._google(fetch)

    def test_without_keys_nothing_is_consulted(self):
        with patch.dict(os.environ, {"CAMELLO_JSEARCH_KEY": "", "CAMELLO_JOOBLE_KEY": ""}):
            self.assertEqual(keyed.configured_sources(), {})

    def test_prefers_the_canonical_linkedin_listing(self):
        rows = self.google(JOB, {**JOB, "job_country": "US"}, {**JOB, "apply_options": []})
        job, = catalog.prepare(keyed.GOOGLE, rows)
        self.assertEqual(job["url"], "https://www.linkedin.com/jobs/view/4123456789")
        self.assertEqual((job["publisher"], job["experience"], job["skills"]), ("LinkedIn", "2 años", ["PLC", "Automatización"]))
        self.assertNotIn("Mínimo", str(job["description"]))
        self.assertEqual(self.calls[0][1]["headers"], {"x-api-key": "clave-de-prueba"})
        self.assertNotIn("clave", self.calls[0][0])

    def test_reads_the_answer_google_gives_for_colombia(self):
        real = {**JOB, "job_country": None, "job_city": None, "job_location": "La Estrella, Antioquia     •  a través de LinkedIn",
                "job_employment_type": "Tiempo completo y Pasantía"}
        jooble = {**real, "job_title": "Otro cargo", "apply_options": [], "job_apply_link": "https://co.jooble.org/jdp/-8725504140759592125"}
        jobs = {job["publisher"]: job for job in catalog.prepare(keyed.GOOGLE, self.google(real, jooble))}
        self.assertEqual(set(jobs), {"LinkedIn", "Jooble"})
        self.assertEqual((jobs["LinkedIn"]["location"], jobs["LinkedIn"]["contract"]), ("La Estrella", "Práctica o pasantía"))

    def test_a_new_key_starts_with_several_queries(self):
        asked = []
        for _ in range(3):
            keyed._rotate(keyed.GOOGLE, lambda q: asked.append(q) or [])
        self.assertEqual(len(set(asked)), len(asked))
        self.assertLessEqual(len(asked), keyed._START * 2)

    def test_undated_offers_are_kept_without_inventing_a_date(self):
        job, = catalog.prepare(keyed.GOOGLE, self.google({**JOB, "job_posted_at_datetime_utc": None}))
        self.assertEqual(job["published"], "")

    def test_quota_survives_restarts(self):
        with patch.object(keyed, "_START", 1):
            self.google(JOB)
            self.assertEqual(len(self.calls), 1)
            self.assertEqual(len(self.google(JOB)), 1)
            self.assertEqual(self.calls, [])

    def test_quota_rotates_queries_and_stops_at_the_limit(self):
        asked = []
        with patch.dict(os.environ, {"CAMELLO_JSEARCH_LIMIT": "2", "CAMELLO_JSEARCH_QUERIES": "uno; dos"}), patch.object(keyed, "_START", 1):
            for day in (0, 1, 16, 30):  # Enero de 2027.
                keyed._rotate(keyed.GOOGLE, lambda q: asked.append(q) or [], 1_798_761_600 + day * 86400)
            self.assertEqual(asked, ["uno", "dos"])
            keyed._rotate(keyed.GOOGLE, lambda q: asked.append(q) or [], 1_798_761_600 + 40 * 86400)
        self.assertEqual(asked, ["uno", "dos", "uno"])

    def test_a_failure_keeps_previous_offers_and_hides_the_key(self):
        self.google(JOB)

        def broken(query):
            raise ValueError("https://jooble.org/api/clave-jooble")
        with patch("builtins.print") as shown:
            rows = keyed._rotate(keyed.GOOGLE, broken, time.time() + 86400)
        self.assertEqual((len(rows), rows.failed), (1, (keyed.GOOGLE,)))
        self.assertNotIn("clave", str(shown.call_args_list))

    def test_jooble_skips_portals_already_covered(self):
        base = {"title": "Auxiliar <b>contable</b>", "company": "Empresa", "location": "Cali", "snippet": "",
                "updated": f"{catalog.today()}T00:00:00.0000000", "source": "empresa.example"}
        rows = keyed._jooble(lambda url, **o: json.dumps({"jobs": [
            {**base, "link": "https://co.jooble.org/desc/-812345678901?ckey=x"},
            {**base, "link": "https://co.jooble.org/desc/2222222", "source": "co.computrabajo.com"},
            {**base, "link": "https://jooble.org.example.invalid/desc/3333333"}]}).encode())
        job, = catalog.prepare(keyed.JOOBLE, rows)
        self.assertEqual((job["title"], job["url"]), ("Auxiliar contable", "https://co.jooble.org/desc/-812345678901"))


if __name__ == "__main__":
    unittest.main()

import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from backend import catalog
from backend.providers import partner


class PartnerFeedTest(unittest.TestCase):
    def test_feed_admits_recent_colombian_job_and_canonical_url(self):
        job = {
            "country": "CO", "title": "Ingeniero de datos", "company": "Empresa ejemplo",
            "location": "Bogotá", "published": catalog.today(),
            "url": "https://www.linkedin.com/jobs/view/ingeniero-de-datos-1234567890",
        }
        with TemporaryDirectory() as directory:
            path = Path(directory) / "jobs.json"
            path.write_text(json.dumps([
                job, {**job, "country": "US"}, {**job, "url": "https://www.linkedin.com/feed/"},
                {**job, "url": "https://www.linkedin.com.ejemplo.invalid/jobs/view/123"},
            ]), encoding="utf-8")
            with patch.dict(os.environ, {"CAMELLO_LINKEDIN_FEED": str(path)}):
                rows = partner.configured_sources()[partner.LINKEDIN](None)
                jobs = catalog.prepare(partner.LINKEDIN, rows)
                self.assertEqual(len(jobs), 1)
                self.assertEqual(jobs[0]["publisher"], partner.LINKEDIN)
                self.assertEqual(jobs[0]["url"], job["url"])
                old = path.stat().st_mtime - 1000
                os.utime(path, (old, old))
                with self.assertRaises(ValueError):
                    partner.read(partner.LINKEDIN)

    def test_direct_offer_replaces_same_url_from_public_service(self):
        job = {
            "title": "Asesor", "company": "Empresa ejemplo", "location": "Bogotá",
            "published": catalog.today(), "publisher": "Computrabajo",
            "url": "https://co.computrabajo.com/ofertas-de-trabajo/oferta-de-trabajo-de-asesor-" + "A" * 32,
        }
        copy = catalog.prepare(catalog.colombia.SOURCE, [{**job, "company": "Empresa no informada",
                                                         "expires": catalog.today(), "evidence": "SPE"}])
        with patch.dict(os.environ, {"CAMELLO_COMPUTRABAJO_FEED": "feed.json"}):
            direct = catalog.prepare("Computrabajo", [job])
        result, = catalog.combine(copy + direct)
        self.assertEqual(result["company"], job["company"])
        self.assertEqual(result["source"], "Computrabajo")

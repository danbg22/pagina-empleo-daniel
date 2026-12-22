import json
import unittest
from unittest.mock import patch

from backend import catalog
from backend.providers import corporate


class CorporateTest(unittest.TestCase):
    def test_cerrejon_lists_only_current_official_campaigns(self):
        page = '''Postúlate a nuestras vacantes
        <li><h2>Operador/a motoniveladora</h2><p>Fecha límite para postularse: <strong>23 de diciembre de 2026</strong></p>
        <teaser-link url="https://career4.successfactors.com/sfcareer/jobreqcareer?jobId=98604&amp;company=CerrejonProd"></teaser-link></li>'''
        rows = list(corporate.SOURCES[corporate.CERREJON](lambda _: page.encode()))
        self.assertEqual(len(rows), 1)
        with patch.object(catalog, "today", return_value="2026-12-20"):
            job, = catalog.prepare(corporate.CERREJON, rows)
            self.assertTrue(job["activeListing"])
            self.assertEqual(job["published"], "")
            self.assertEqual(job["expires"], "2026-12-23")
            self.assertFalse(catalog.prepare(corporate.CERREJON, [{**rows[0], "url": rows[0]["url"].replace("CerrejonProd", "otro")}]))
        with patch.object(catalog, "today", return_value="2026-12-24"):
            self.assertFalse(catalog.prepare(corporate.CERREJON, rows))

    def test_ashby_requires_colombian_listed_vacancy_and_preserves_date(self):
        source = "Nu Colombia"
        row = {"title": "Analista", "isListed": True, "location": "Bogota",
               "address": {"postalAddress": {"addressCountry": "Colombia", "addressLocality": "Bogota"}},
               "publishedAt": "2026-11-03T10:00:00Z", "workplaceType": "Hybrid",
               "descriptionPlain": "Funciones\nAnalizar indicadores financieros.",
               "jobUrl": "https://jobs.ashbyhq.com/nubank/e666b9b8-9a2e-4626-868e-df72bed12a05"}
        payload = {"jobs": [row, {**row, "isListed": False}, {**row, "address": {}},
                           {**row, "jobUrl": row["jobUrl"].replace("nubank", "otro")}]}
        rows = list(corporate.SOURCES[source](lambda _: json.dumps(payload).encode()))
        with patch.object(catalog, "today", return_value="2026-12-20"):
            job, = catalog.prepare(source, rows)
            self.assertEqual(job["published"], "2026-11-03")
            self.assertEqual(job["location"], "Bogotá")
            self.assertEqual(job["mode"], "Híbrido")
            self.assertEqual(job["description"], row["descriptionPlain"])
            self.assertEqual(catalog.combine([job], "Nu Colombia", "Bogota")[0]["url"], row["jobUrl"])

    def test_tp_rejects_unrelated_forms(self):
        self.assertTrue(corporate.valid_link(corporate.TP, "https://tpjobs.typeform.com/MED-ESP-GEN-Blu?utm_source=tpjobs&utm_term=linea_de_salud"))
        self.assertFalse(corporate.valid_link(corporate.TP, "https://other.typeform.com/MED-ESP-GEN-Blu?utm_source=tpjobs&utm_term=linea_de_salud"))

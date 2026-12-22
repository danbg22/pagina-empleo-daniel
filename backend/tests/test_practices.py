"""Reconocimiento, barrido y vigencia de prácticas y contratos de aprendizaje."""
import json
import unittest
from datetime import date
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

from backend import catalog
from backend.practices import APPRENTICESHIP, INTERNSHIP, classify
from backend.providers import colombia as spe
from backend.server import parameters
from backend.tests.test_colombia import record

DAY = date(2026, 5, 4)


class PracticeTests(unittest.TestCase):
    def test_titles(self):
        for title, expected in (
            ("Aprendiz SENA - Santa Marta", APPRENTICESHIP),
            ("Aprendices técnicos / Tecnólogos Barranquilla", APPRENTICESHIP),
            ("Contrato de aprendizaje o cuota SENA - Ley 2466", APPRENTICESHIP),
            ("Practicante Universitario en SST", INTERNSHIP),
            ("PRÁCTICA LABORAL – TÉCNICO/A", INTERNSHIP),
            ("Pasantía modalidad de grado", INTERNSHIP),
            ("Convocatoria para practicantes", INTERNSHIP),
            ("Judicante", INTERNSHIP),
            ("Coordinador de aprendices", ""),
            ("Instructor SENA etapa productiva", ""),
            ("Analista de selección de practicantes", ""),
            ("Auditor interno", ""),
            ("International Sales Manager", ""),
            ("Profesional en buenas prácticas de manufactura", ""),
        ):
            with self.subTest(title=title):
                self.assertEqual(classify(title), expected)

    def test_declared_or_described(self):
        self.assertEqual(classify("Estudiante de ingeniería mecánica", declared=True), INTERNSHIP)
        self.assertEqual(classify("Jefe de ventas", declared=True), "")
        self.assertEqual(classify("Auxiliar", text="Se ofrece contrato de aprendizaje"), APPRENTICESHIP)
        self.assertEqual(classify("Auxiliar", text="No aplica para contrato de aprendizaje"), "")

    def test_spe_row(self):
        row = record(TITULO_VACANTE="PL – PRÃ\x81CTICANTE DE LOGÃ\x8dSTICA", TIPO_CONTRATO="Otra",
                     MESES_EXPERIENCIA_CARGO=0)
        job = spe._job(row, DAY)
        self.assertEqual(job["title"], "Prácticante de logística")
        text = "Funciones de talento humano y contrato de aprendizaje"
        self.assertNotIn("practice", spe._job(record(DESCRIPCION_VACANTE=text), DAY))
        entry = record(DESCRIPCION_VACANTE=text, MESES_EXPERIENCIA_CARGO=0)
        self.assertEqual(spe._job(entry, DAY)["practice"], APPRENTICESHIP)
        self.assertEqual(spe._job(record(PLAZA_PRACTICA=1), DAY)["practice"], INTERNSHIP)

    def test_sweep_and_search_keep_only_practices(self):
        urls = []

        def fetch(url, context):
            query = parse_qs(urlsplit(url).query)
            urls.append(query)
            rows = [record()]
            if "PLAZA_PRACTICA" in query:
                link = "https://www.magneto365.com/co/empleos/practicante-77"
                rows.append(record(CODIGO_VACANTE="77", TITULO_VACANTE="Practicante", DETALLES_PRESTADOR=[
                    {"NOMBRE_PRESTADOR": "MAGNETO GLOBAL S.A.S.", "URL_DETALLE_VACANTE": link}]))
            return json.dumps({"resultados": rows}).encode()

        jobs = spe.SOURCES[spe.SOURCE](fetch)
        self.assertEqual({job["title"] for job in jobs}, {"Auxiliar contable", "Practicante"})
        self.assertTrue(any(query.get("PLAZA_PRACTICA") == ["1"] for query in urls))
        urls.clear()
        found = spe.search_practices(fetch, "Diseño", "Medellin")
        self.assertEqual([job["title"] for job in found], ["Practicante"])
        self.assertEqual([query["MUNICIPIO"] for query in urls], [["MEDELLÍN"]] * 2)
        self.assertEqual([query["BUSQUEDA"] for query in urls], [["Diseno"], ["practicante Diseno"]])

    def test_practice_search_survives_one_failure_but_not_two(self):
        def partial(url, context):
            if "PLAZA_PRACTICA" in url:
                raise TimeoutError()
            return json.dumps({"resultados": [record(TITULO_VACANTE="Practicante")]}).encode()

        def outage(url, context):
            raise TimeoutError()

        self.assertEqual(len(spe.search_practices(partial)), 1)
        with self.assertRaises(TimeoutError):
            spe.search_practices(outage)

    @patch.object(catalog, "today", return_value="2026-07-20")
    def test_open_boards_keep_practices_and_fill_the_contract(self, _):
        def job(number, title, published):
            return dict(title=title, company="SGS", location="Bogotá", published=published,
                        url=f"https://jobs.smartrecruiters.com/SGS/{number}")

        rows = catalog.prepare("SmartRecruiters", [
            job(1, "Practicante de mercadeo", "2026-05-22"),
            job(2, "Practicante de mercadeo", "2026-03-01"),
            job(3, "Analista de mercadeo", "2026-03-01"),
            {**job(4, "Marketing", "2026-07-19"), "contract": "Prácticas"},
        ])
        self.assertEqual([row["url"][-1] for row in rows], ["1", "4"])
        self.assertEqual({row["contract"] for row in rows}, {INTERNSHIP})

    def test_catalog_filter_and_parameters(self):
        self.assertEqual(parameters("q=ventas&practices=1"), ("ventas", "", 1, True))
        self.assertEqual(parameters("q=ventas"), ("ventas", "", 1))
        with self.assertRaises(ValueError):
            parameters("practices=si")
        store = catalog.Catalog()
        with patch.object(spe, "search_practices", return_value=[]) as practices, \
                patch.object(spe, "search") as regular:
            self.assertEqual(store.search("ventas", "", 1, True)["jobs"], [])
        practices.assert_called_once()
        regular.assert_not_called()


if __name__ == "__main__":
    unittest.main()

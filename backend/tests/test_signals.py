"""Etiquetas que alimentan «Ofertas para mí»."""
import re
import unittest
from datetime import date
from pathlib import Path

from backend import signals
from backend.providers import colombia as spe
from backend.tests.test_colombia import record


class SignalsTest(unittest.TestCase):
    def test_labels_match_the_ones_used_by_the_app(self):
        source = (Path(__file__).parents[2] / "lib" / "match.dart").read_text(encoding="utf-8")
        careers = source.split("careerSkills = ")[1].split("};")[0]
        self.assertEqual(set(re.findall(r"^  '([^']+)': \[", careers, re.M)), set(signals.CAREERS))
        groups = source.split("skillGroups = ")[1].split("};")[0]
        skills = [x for body in re.findall(r"\[(.*?)\]", groups, re.S) for x in re.findall(r"'([^']+)'", body)]
        self.assertEqual(len(skills), len(set(skills)))
        self.assertEqual(set(skills), set(signals.SKILLS))
        for label in signals.STAGES:
            self.assertIn(f"'{label}'", source)
        for label in signals.REQUIREMENTS:
            if label != signals.CAMPUS:
                self.assertIn(f"'{label}'", source)

    def test_reads_careers_skills_and_stages(self):
        found = signals.read("Ingeniero junior", (
            "Buscamos recién egresados o estudiantes de últimos semestres de ingeniería mecatrónica, "
            "electrónica o eléctrica con manejo de PLC, SCADA y C++. Materias terminadas."))
        self.assertLessEqual({"Ingeniería Mecatrónica", "Ingeniería Electrónica", "Ingeniería Eléctrica"},
                             set(found["careers"]))
        self.assertLessEqual({"PLC", "SCADA", "C y C++"}, set(found["skills"]))
        self.assertEqual(set(found["accepts"]), {signals.RECENT, signals.ENDING, signals.FINISHING})

    def test_avoids_partial_words_and_common_expressions(self):
        found = signals.read("Auxiliar contable", "Facturación electrónica, sapiencia y rapidez en Java Island")
        self.assertNotIn("careers", found)
        self.assertNotIn("SAP", found["skills"])
        self.assertEqual(signals.read("Mesero", "Turnos rotativos"), {})

    def test_spe_keeps_labels_but_not_the_text(self):
        text = "Ingeniería mecatrónica con PLC. Dato que no debe conservarse."
        job = spe._job(record(DESCRIPCION_VACANTE=text), date(2026, 5, 4))
        self.assertIn("PLC", job["signals"]["skills"])
        self.assertNotIn("conservarse", str(job))

    def test_external_signals_are_filtered(self):
        self.assertEqual(signals.valid({"skills": ["PLC", "Otra", 3], "careers": "x", "extra": ["PLC"]}),
                         {"skills": ["PLC"]})
        self.assertEqual(signals.valid(None), {})


    def test_reads_the_experience_written_in_the_text(self):
        for text, months in {
            "Mínimo un (1) año de experiencia en labores": 12,
            "EXPERIENCIA: 18 meses (en mantenimiento)": 18,
            "Entre 1 y 2 años de experiencia en el sector": 12,
            "De 0 a 1.5 años de experiencia": 0,
            "Experiencia general mínima de 4 años y experiencia específica mínima de 2 años": 24,
            "5+ years of experience with Python": 60,
            "Empresa colombiana con más de 9 años de experiencia": None,
            "Deseable 1 año de experiencia": None,
            "Formación Academica y Experiencia Técnico Electrónico o afines. 2 años en mantenimiento de equipos": 24,
            "Experiencia: 6 meses como auxiliar": 6,
            "Administración de empresas, ingeniería industrial o afines. Experiencia entre 1 y 3 años en procesos": 12,
            "Experiencia superior a tres (3) años desempeñando cargos afines": 36,
            "Bachiller sin experiencia o con ideal de 6 meses en cargos similares": None,
            "Sin experiencia. Contrato de 1 año en Bogotá": None,
            "Contamos con experiencia y llevamos 20 años en el mercado": None,
            "Edad entre 25 y 35 años": None,
        }.items():
            self.assertEqual(signals.experience(text), months, text)

    def test_text_corrects_an_unreported_experience(self):
        row = dict(DESCRIPCION_VACANTE="Se requieren 2 años de experiencia en plantas.")
        job = spe._job(record(**row, MESES_EXPERIENCIA_CARGO=0), date(2026, 5, 4))
        self.assertEqual(job["experience"], "2 años")
        job = spe._job(record(**row, MESES_EXPERIENCIA_CARGO=6), date(2026, 5, 4))
        self.assertEqual(job["experience"], "6 meses")

    def test_official_months_arrive_multiplied_by_twelve(self):
        for raw, expected in {0: 0, 72: 6, 144: 12, 432: 36, 999: None, None: None}.items():
            self.assertEqual(spe._months({"MESES_EXPERIENCIA_CARGO": raw}, spe.SOURCE), expected)
        self.assertEqual(spe._months({"MESES_EXPERIENCIA_CARGO": 24}, "Computrabajo"), 24)

    def test_reads_requirements_unless_optional(self):
        for text, expected in {
            "Contar con tarjeta profesional CONTE o CONALTEL": [signals.TECHNICIAN],
            "Tarjeta profesional vigente y moto propia": [signals.CARD, signals.VEHICLE],
            "Deseable contar con matrícula CONTE": None,
            "Curso avanzado de trabajo seguro en alturas": [signals.HEIGHTS],
            "No haber tenido contrato de aprendizaje anteriormente": [signals.FIRST_CONTRACT],
        }.items():
            self.assertEqual(signals.read("Cargo", text).get("requires"), expected, text)

    def test_restores_letters_lost_by_the_source(self):
        for text, expected in {"PRÃ\ufffdCTICA ELECTROMECÃ\ufffdNICA": "PRÁCTICA ELECTROMECÁNICA",
                               "VEHÃ\ufffdCULO": "VEHÍCULO", "INGENIERÃ\ufffdA": "INGENIERÍA"}.items():
            self.assertEqual(spe._text(text), expected)


if __name__ == "__main__":
    unittest.main()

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
        self.assertEqual(job["signals"]["skills"], ["PLC"])
        self.assertNotIn("conservarse", str(job))

    def test_external_signals_are_filtered(self):
        self.assertEqual(signals.valid({"skills": ["PLC", "Otra", 3], "careers": "x", "extra": ["PLC"]}),
                         {"skills": ["PLC"]})
        self.assertEqual(signals.valid(None), {})


if __name__ == "__main__":
    unittest.main()

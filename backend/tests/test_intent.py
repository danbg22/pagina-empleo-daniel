"""Interpretación de consultas y aplicación local de restricciones verificables."""

import unittest

from backend.intent import parse


TODAY = "2026-12-22"


class IntentTests(unittest.TestCase):
    def test_keeps_occupations_companies_and_technical_names(self):
        for text in ("seguridad y salud para el trabajo", "Redes", "trabajo social", "Nu Colombia",
                     "desarrollo de software", "Banco de Bogotá", "C++", "C#", ".NET",
                     "control remoto", "profesora de prácticas", "instructor de aprendices",
                     "1625965177-2645"):
            with self.subTest(text=text):
                intent = parse(text)
                self.assertEqual(intent.text, text)
                self.assertEqual(intent.description(), "")

    def test_city_from_query_or_manual_field(self):
        intent = parse("¡Busco trabajo como auxiliar de enfermería en Bogota, D.C.!")
        self.assertEqual((intent.text, intent.city), ("auxiliar de enfermería", "Bogotá"))
        self.assertTrue(intent.accepts({"location": "Bogota, D.C."}, TODAY))
        self.assertEqual(parse("asesor en Cali", "medellin").city, "Medellín")
        self.assertFalse(parse("en Cali").accepts({"location": "California"}, TODAY))
        self.assertTrue(parse("en Cali").accepts({"location": "Santiago de Cali"}, TODAY))
        self.assertEqual(parse("ventas", "Colombia").city, "")
        self.assertEqual(parse("ventas", "Ocaña").city, "Ocaña")

    def test_filters_form_a_conjunction_and_modes_allow_alternatives(self):
        intent = parse("¿Busco ofertas de ventas en Medellin, remotas o híbridas sin experiencia?")
        self.assertEqual(intent.text, "ventas")
        self.assertEqual(intent.description(), "Medellín · Remoto o Híbrido · Sin experiencia")
        job = {"location": "Medellín", "mode": "Híbrido", "experience": "0 meses reportados"}
        self.assertTrue(intent.accepts(job, TODAY))
        self.assertTrue(intent.accepts(job | {"mode": "Remoto"}, TODAY))
        for change in ({"location": "Cali"}, {"mode": "Presencial"}, {"experience": "1 año"},
                       {"experience": ""}, {"mode": ""}):
            self.assertFalse(intent.accepts(job | change, TODAY))
        self.assertEqual(parse("trabajo desde casa").modes, ("Remoto",))
        self.assertEqual(parse("no remoto").modes, ())

    def test_practices_and_entry_level(self):
        intent = parse("busco prácticas en marketing sin experiencia")
        self.assertTrue(intent.practices)
        self.assertEqual(intent.text, "marketing")
        self.assertTrue(intent.accepts({"practice": "Pasantía"}, TODAY))
        self.assertFalse(intent.accepts({"experience": "Sin experiencia"}, TODAY))
        self.assertFalse(intent.accepts({"practice": "Pasantía", "experience": "2 años"}, TODAY))

    def test_money_formats_currency_and_strict_lower_bound(self):
        for amount in ("desde $2.500.000", "con salario de 2,5 millones", ">=2500000 COP"):
            intent = parse("diseñador " + amount)
            self.assertEqual(intent.text, "diseñador")
            self.assertEqual(intent.description(), "Desde $2.500.000")
            self.assertTrue(intent.accepts({"currency": "COP", "salaryMin": 2500000}, TODAY))
            self.assertFalse(intent.accepts({"currency": "USD", "salaryMin": 2500000}, TODAY))
            self.assertFalse(intent.accepts({}, TODAY))
        self.assertFalse(parse("más de 2 millones").accepts({"currency": "COP", "salaryMin": 2000000}, TODAY))
        self.assertFalse(parse("hasta 3 millones").accepts(
            {"currency": "COP", "salaryMin": 2000000, "salaryMax": 3500000}, TODAY))

    def test_recent_dates_do_not_include_undated_or_future_jobs(self):
        query = parse("auxiliar de bodega en los últimos 7 días")
        self.assertEqual(query.text, "auxiliar de bodega")
        self.assertTrue(query.accepts({"published": "2026-12-16"}, TODAY))
        for published in ("2026-12-15", "2026-12-23", "", None):
            self.assertFalse(query.accepts({"published": published}, TODAY))
        self.assertEqual(parse("empleos publicados hoy").description(), "Hoy")

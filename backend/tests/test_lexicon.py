"""Equivalencias entre el lenguaje del candidato y los cargos publicados."""
import unittest

from backend.lexicon import VOCABULARY, normalize, provider_term, tokens


class LexiconTest(unittest.TestCase):
    def test_sst_examples_from_catalog(self):
        for term in (
            "seguridad y salud para el trabajo", "Seguridad y Salud en el Trabajo",
            "SG-SST", "S.G.S.S.T.", "s.g. sst", "SISO", "HSE", "HSEQ", "SSTA",
            "Salud ocupacional", "prevención de riesgos laborales", "seguridad industrial",
            "Occupational Health and Safety", "sistema de gestión de la seguridad y salud en el trabajo",
        ):
            with self.subTest(term=term):
                self.assertEqual(tokens(term), ("sst",))
        self.assertEqual(provider_term("sst"), "SST")
        self.assertEqual(tokens("Inspectora de seguridad y salud para el trabajo"), ("inspector", "sst"))
        self.assertEqual(tokens("Coordinador(a) de SG-SST"), ("coordinador", "sst"))

    def test_unrelated_security_and_health_topics(self):
        for title in ("guardas de seguridad", "trabajo de vigilancia", "enfermería y salud pública",
                      "seguridad informática", "gestión de riesgos financieros", "analista de sistemas",
                      "asistente de salud", "asst", "sst123", "seguridad social"):
            with self.subTest(title=title):
                self.assertNotIn("sst", tokens(title))

    def test_natural_functions_and_occupations(self):
        for sentence, title in (
            ("Busco empleo para atender clientes", "Customer service"),
            ("Quiero trabajar en servicio al cliente", "atención al cliente"),
            ("atender llamadas", "Call center"),
            ("llevar la contabilidad", "Contadoras"),
            ("manejar nómina", "Payroll"),
            ("manejar montacargas", "Operadora de montacargas"),
            ("vender productos", "Asesores comerciales"),
            ("cuidar pacientes", "enfermería"),
            ("repartir pedidos", "domiciliarios"),
            ("trabajo social", "trabajadoras sociales"),
            ("busco trabajo como auxiliar de bodega", "Warehouse assistant"),
            ("analistas de datos", "Data analyst"),
            ("programar en C++", "desarrolladora C++"),
            ("redes sociales", "community manager"),
        ):
            with self.subTest(title=title):
                self.assertTrue(tokens(sentence))
                self.assertCountEqual(tokens(sentence), tokens(title))

    def test_unicode_and_technical_terms(self):
        self.assertEqual(normalize("  MeDeLLI\u0301N — Bogotá, D.C. "), "medellin bogota d c")
        self.assertEqual(tokens("C++, C# y .NET"), ("c++", "c#", ".net"))
        self.assertEqual(tokens("AWS / Windows"), ("aws", "windows"))
        self.assertEqual(tokens("  ¿?! . & / "), ())
        self.assertEqual(tokens("trabajo"), ("trabajo",))
        self.assertEqual(provider_term("python"), "python")
        self.assertEqual(tokens(provider_term("atencioncliente")), ("atencioncliente",))
        self.assertTrue({"ingeniero", "ingenieras", "nomina", "laborales", "sst"} <= VOCABULARY)

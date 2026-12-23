"""Integración de consulta, índice interno y proveedor remoto."""
import json
from unittest.mock import patch
from backend import catalog, server
from backend.search import compile_query, functions
from backend.tests.test_catalog import FixedDateTest, SMART, SPE, vacancy, spe


class NaturalSearchTests(FixedDateTest):
    def test_sst_equivalents_exclude_unrelated_security(self):
        titles = ["Analista SST", "Coordinadora de salud ocupacional", "Supervisor HSEQ",
                  "Profesional SG-SST", "Seguridad y salud en el trabajo", "Guarda de seguridad",
                  "Analista de seguridad informática", "Auxiliar de salud"]
        jobs = catalog.prepare(SMART, [vacancy(str(i+1), title=t) for i, t in enumerate(titles)])
        for query in ("seguridad y salud para el trabajo", "SST", "salud ocupacional",
                      "prevención de riesgos laborales", "seguriddad y salud para el trabajo"):
            with self.subTest(query=query):
                self.assertEqual({j["title"] for j in catalog.combine(jobs, query)}, set(titles[:5]))

    def test_private_functions_and_metadata(self):
        items = catalog.prepare(SPE, [spe(title="Agente", _duties=functions(
            "Requiere atender clientes. Dato privado 3101234567"), _code="1234567")])
        for q in ("Quiero atender clientes", "servicio al cliente", "1234567", "Magneto"):
            result, = catalog.combine(items, q)
            self.assertNotIn("privado", json.dumps(result))
            self.assertNotIn("_index", result)

    @patch("backend.catalog.colombia.search")
    def test_natural_language_remote_cache_and_filters(self, search):
        search.return_value = [spe(title="Inspector SST", location="Bogotá", mode="Remoto"),
                               spe("2", title="Médico", location="Bogotá", mode="Presencial")]
        store = catalog.Catalog()
        for query in ("busco seguridad y salud para el trabajo remoto en Bogota", "SST remoto en Bogotá"):
            data = store.search(query)
            self.assertEqual([j["title"] for j in data["jobs"]], ["Inspector SST"])
            self.assertIn("SST", data["interpretation"])
        search.assert_called_once_with(catalog.fetch, "SST", "Bogotá", 1)

    def test_alternatives_typo_and_technical_terms(self):
        jobs = catalog.prepare(SMART, [vacancy("1", title="Desarrolladora C++"),
                                     vacancy("2", title="Contador"), vacancy("3", title="Operador")])
        self.assertEqual(len(catalog.combine(jobs, "desarollador o contador")), 2)
        self.assertEqual(len(catalog.combine(jobs, "C++")), 1)
        self.assertFalse(catalog.combine(jobs, "C#"))
        self.assertEqual(compile_query("Redes").provider, "Redes")

    def test_sst_compliance_does_not_make_a_warehouse_job_an_sst_role(self):
        items = catalog.prepare(SMART, [
            vacancy("1", title="Operario de bodega", description="Cumplir todas las normas de SST"),
            vacancy("2", title="Supervisor de obra", description="Se exige licencia vigente en SST"),
        ])
        self.assertEqual([j["title"] for j in catalog.combine(items, "SST")], ["Supervisor de obra"])

    def test_negated_functions_not_inferred_from_skills(self):
        items = catalog.prepare(SMART, [
            vacancy("1", title="Agente", description="Sin atención al cliente"),
            vacancy("2", title="Soporte", description="No incluye atención a clientes"),
            vacancy("3", title="Agente en línea", description="Atender clientes desde la oficina"),
        ])
        self.assertEqual([j["title"] for j in catalog.combine(items, "servicio al cliente")], ["Agente en línea"])

    def test_question_and_salary_punctuation(self):
        from urllib.parse import urlencode
        text = "¿Hay empleo de ventas en Bogotá desde $2.000.000?"
        self.assertEqual(server.parameters(urlencode({"q": text}))[0], text)
        self.assertEqual(compile_query(text).alternatives, (("ventas",),))
        self.assertEqual(compile_query(text).filters.salary_min, 2000000)
        self.assertEqual(compile_query("ventas con salario mayor a 2 millones").filters.salary_min, 2000001)

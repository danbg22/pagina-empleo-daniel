"""Las empresas de Ashby se validan también en la app."""
from pathlib import Path
import re
import unittest

from backend import catalog
from backend.providers import corporate


class BoardsTest(unittest.TestCase):
    def test_app_accepts_the_same_ashby_boards(self):
        source = (Path(__file__).parents[2] / "lib" / "portals.dart").read_text(encoding="utf-8")
        block = source.split("const _ashby = {")[1].split("};")[0]
        self.assertEqual({name: board for board, name in re.findall(r"'([^']+)': '([^']+)'", block)}, corporate.ASHBY)

    def test_generic_calls_are_not_vacancies(self):
        self.assertEqual(catalog._title("¿No ves tu vacante ideal? Aplica para poder conocernos"), "")
        self.assertEqual(catalog._title("Analista de tesorería"), "Analista de tesorería")


if __name__ == "__main__":
    unittest.main()

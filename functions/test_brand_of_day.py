"""Pruebas de brand_of_day.py, sin emulador.

Desde functions/:  venv\\Scripts\\python -m unittest -v
"""

import random
import unittest
from datetime import datetime, timezone

import brand_of_day as bod


class CountByBrandTest(unittest.TestCase):
    def test_cuenta_e_ignora_vacias(self):
        counts = bod.count_by_brand(["Dior", "Chanel", "Dior", " Dior ", "", None, 3])
        self.assertEqual(counts, {"Dior": 3, "Chanel": 1})


class PickBrandTest(unittest.TestCase):
    COUNTS = {"Dior": 40, "Chanel": 25, "Tauer": 4, "Rara": 2}

    def test_misma_semilla_mismo_resultado(self):
        a = bod.pick_brand(self.COUNTS, [], random.Random(42))
        b = bod.pick_brand(self.COUNTS, [], random.Random(42))
        self.assertEqual(a, b)

    def test_nunca_sale_una_marca_con_menos_de_3(self):
        rng = random.Random(1)
        picks = {bod.pick_brand(self.COUNTS, [], rng) for _ in range(500)}
        self.assertNotIn("Rara", picks)
        self.assertEqual(picks, {"Dior", "Chanel", "Tauer"})

    def test_no_repite_las_recientes(self):
        rng = random.Random(7)
        for _ in range(200):
            self.assertEqual(bod.pick_brand(self.COUNTS, ["Dior", "Chanel"], rng), "Tauer")

    def test_si_todas_son_recientes_repite_antes_que_nada(self):
        pick = bod.pick_brand(self.COUNTS, ["Dior", "Chanel", "Tauer"], random.Random(3))
        self.assertIn(pick, {"Dior", "Chanel", "Tauer"})

    def test_sin_marcas_elegibles_devuelve_none(self):
        self.assertIsNone(bod.pick_brand({"Rara": 2}, [], random.Random(0)))
        self.assertIsNone(bod.pick_brand({}, [], random.Random(0)))

    def test_peso_raiz_cuadrada(self):
        # 100 perfumes pesan 10 y 4 pesan 2: la grande sale ~5 veces más,
        # no 25 veces más.
        rng = random.Random(123)
        picks = [bod.pick_brand({"Grande": 100, "Pequena": 4}, [], rng) for _ in range(6000)]
        ratio = picks.count("Grande") / picks.count("Pequena")
        self.assertAlmostEqual(ratio, 5, delta=0.6)


class RecentTest(unittest.TestCase):
    def test_nueva_delante_sin_repetir_y_como_mucho_7(self):
        recent = ["a", "b", "c", "d", "e", "f", "g"]
        self.assertEqual(bod.update_recent(recent, "x"), ["x", "a", "b", "c", "d", "e", "f"])
        self.assertEqual(bod.update_recent(["a", "b"], "b"), ["b", "a"])

    def test_previous_recent(self):
        doc = {"date": "2026-12-14", "recent": ["Dior", "Chanel"]}
        self.assertEqual(bod.previous_recent(doc, "2026-12-15"), ["Dior", "Chanel"])
        # Ejecución forzada el mismo día: la de hoy se sustituye
        self.assertEqual(bod.previous_recent(doc, "2026-12-14"), ["Chanel"])
        self.assertEqual(bod.previous_recent(None, "2026-12-15"), [])


class MadridDateTest(unittest.TestCase):
    def test_usa_la_fecha_de_madrid(self):
        # 23:30 UTC del 14 de diciembre ya es 15 en Madrid (UTC+1)
        now = datetime(2026, 12, 14, 23, 30, tzinfo=timezone.utc)
        self.assertEqual(bod.madrid_date(now), "2026-12-15")
        # En verano Madrid es UTC+2
        now = datetime(2026, 7, 1, 22, 30, tzinfo=timezone.utc)
        self.assertEqual(bod.madrid_date(now), "2026-07-02")


if __name__ == "__main__":
    unittest.main()

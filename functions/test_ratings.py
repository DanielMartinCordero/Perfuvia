"""Pruebas de ratings.py, sin emulador.

Desde functions/:  venv\\Scripts\\python -m unittest -v
"""

import unittest

import ratings


class ParseStarsTest(unittest.TestCase):
    def test_acepta_enteros_de_1_a_5(self):
        for n in range(1, 6):
            self.assertEqual(ratings.parse_stars({"stars": n}), n)

    def test_rechaza_lo_demas(self):
        for body in [
            None,
            [],
            {},
            {"stars": 0},
            {"stars": 6},
            {"stars": -1},
            {"stars": True},  # bool es int en Python
            {"stars": 4.0},
            {"stars": "4"},
            {"stars": None},
        ]:
            self.assertIsNone(ratings.parse_stars(body), body)


class ParseRatingPathTest(unittest.TestCase):
    def test_saca_el_id(self):
        self.assertEqual(ratings.parse_rating_path("/perfumes/abc123/rating"), "abc123")
        self.assertEqual(ratings.parse_rating_path("/perfumes/abc/rating/"), "abc")

    def test_rechaza_rutas_raras(self):
        for path in [
            None,
            "",
            "/perfumes//rating",
            "/perfumes/./rating",
            "/perfumes/../rating",
            "/perfumes/a/b/rating",
            "/perfumes/abc",
            "/perfume/abc/rating",
            "/perfumes/" + "x" * 101 + "/rating",
        ]:
            self.assertIsNone(ratings.parse_rating_path(path), path)

    def test_id_de_100_caracteres_vale(self):
        long_id = "x" * 100
        self.assertEqual(ratings.parse_rating_path(f"/perfumes/{long_id}/rating"), long_id)


class VoteMathTest(unittest.TestCase):
    def test_primer_voto(self):
        self.assertEqual(ratings.apply_vote(None, None, 4), {"count": 1, "sum": 4})
        self.assertEqual(ratings.apply_vote({"count": 2, "sum": 7}, None, 5), {"count": 3, "sum": 12})

    def test_cambiar_voto_no_suma_votos(self):
        self.assertEqual(ratings.apply_vote({"count": 3, "sum": 12}, 5, 2), {"count": 3, "sum": 9})

    def test_quitar_voto(self):
        self.assertEqual(ratings.remove_vote({"count": 3, "sum": 9}, 2), {"count": 2, "sum": 7})
        self.assertEqual(ratings.remove_vote({"count": 1, "sum": 4}, 4), {"count": 0, "sum": 0})

    def test_quitar_sin_voto_no_cambia_nada(self):
        self.assertEqual(ratings.remove_vote({"count": 2, "sum": 7}, None), {"count": 2, "sum": 7})

    def test_nunca_negativo(self):
        self.assertEqual(ratings.remove_vote(None, 5), {"count": 0, "sum": 0})
        self.assertEqual(ratings.remove_vote({"count": 2, "sum": 3}, 5), {"count": 1, "sum": 0})


class PublicRatingTest(unittest.TestCase):
    def test_media_redondeada_y_sin_sum(self):
        result = ratings.public_rating("p1", {"count": 12, "sum": 41})
        self.assertEqual(
            result, {"perfumeId": "p1", "average": 3.42, "count": 12, "enoughVotes": True}
        )
        self.assertNotIn("sum", result)

    def test_con_pocos_votos_no_se_publica_nada(self):
        hidden = {"perfumeId": "p1", "average": None, "count": None, "enoughVotes": False}
        self.assertEqual(ratings.public_rating("p1", None), hidden)
        self.assertEqual(ratings.public_rating("p1", {"count": 9, "sum": 45}), hidden)

    def test_justo_en_el_minimo_se_publica(self):
        result = ratings.public_rating("p1", {"count": 10, "sum": 40})
        self.assertEqual(result["average"], 4.0)
        self.assertEqual(result["count"], 10)


if __name__ == "__main__":
    unittest.main()

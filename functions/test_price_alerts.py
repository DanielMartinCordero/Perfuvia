"""Pruebas de price_alerts.py, sin emulador.

Desde functions/:  venv\\Scripts\\python -m unittest -v
"""

import os
import unittest
from unittest import mock

import price_alerts as pa


class BestPriceTest(unittest.TestCase):
    def test_el_mas_barato_en_stock(self):
        prices = [
            {"storeName": "Primor", "price": 64.95, "inStock": True},
            {"storeName": "Druni", "price": 59.9, "inStock": True},
            {"storeName": "Sephora", "price": 40, "inStock": False},
        ]
        self.assertEqual(pa.best_price(prices), (59.9, "Druni"))

    def test_sin_inStock_cuenta_como_disponible(self):
        self.assertEqual(pa.best_price([{"storeName": "A", "price": 50}]), (50.0, "A"))

    def test_sin_ofertas_validas_es_none(self):
        self.assertIsNone(pa.best_price(None))
        self.assertIsNone(pa.best_price([]))
        self.assertIsNone(pa.best_price([{"price": 0}, {"price": "10"}, {"price": True}, "x"]))
        self.assertIsNone(pa.best_price([{"price": 30, "inStock": False}]))


class ShouldNotifyTest(unittest.TestCase):
    def test_avisa_si_baja_sin_objetivo(self):
        self.assertTrue(pa.should_notify(60, 55, None, None))

    def test_no_avisa_si_no_baja(self):
        self.assertFalse(pa.should_notify(60, 60, None, None))
        self.assertFalse(pa.should_notify(60, 65, None, None))
        self.assertFalse(pa.should_notify(None, 50, None, None))
        self.assertFalse(pa.should_notify(60, None, None, None))

    def test_respeta_el_precio_objetivo(self):
        self.assertFalse(pa.should_notify(60, 55, 50, None))  # aún por encima
        self.assertTrue(pa.should_notify(60, 50, 50, None))   # justo en el objetivo
        self.assertTrue(pa.should_notify(60, 45, 50, None))

    def test_no_repite_el_mismo_aviso(self):
        self.assertFalse(pa.should_notify(60, 50, None, 50))  # ya avisado de 50
        self.assertTrue(pa.should_notify(60, 45, None, 50))   # más barato aún


class TextTest(unittest.TestCase):
    def test_formato_espanol(self):
        self.assertEqual(pa.format_price(59.9), "59,90")
        self.assertEqual(
            pa.notification_body("Le Beau", 49.5, "Druni"),
            "Le Beau: ahora 49,50 € en Druni",
        )


class PublishLiveTest(unittest.TestCase):
    def test_sin_configuracion_no_hace_nada(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith("WS_PUBLISH_")}
        with mock.patch.dict(os.environ, env, clear=True), \
                mock.patch("urllib.request.urlopen") as urlopen:
            self.assertFalse(pa.publish_live("4573", 49.95, "Druni"))
            urlopen.assert_not_called()

    def test_si_falla_no_lanza(self):
        env = {"WS_PUBLISH_URL": "http://localhost:1", "WS_PUBLISH_SECRET": "x"}
        with mock.patch.dict(os.environ, env), \
                mock.patch("urllib.request.urlopen", side_effect=OSError("caído")):
            self.assertFalse(pa.publish_live("4573", 49.95, "Druni"))


if __name__ == "__main__":
    unittest.main()

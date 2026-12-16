"""Pruebas de donations.py, sin emulador ni Stripe.

Desde functions/:  venv\\Scripts\\python -m unittest -v
"""

import unittest

import donations as dn


class ParseAmountTest(unittest.TestCase):
    def test_solo_los_importes_permitidos(self):
        for amount in (2, 5, 10):
            self.assertEqual(dn.parse_amount({"amountEur": amount}), amount)

    def test_rechaza_cualquier_otro(self):
        for body in ({"amountEur": 3}, {"amountEur": 0}, {"amountEur": -5},
                     {"amountEur": 5.5}, {"amountEur": "5"}, {"amountEur": True},
                     {"amountEur": 1000}, {}, None, [5]):
            self.assertIsNone(dn.parse_amount(body), body)


class WebhookActionTest(unittest.TestCase):
    def test_pagado(self):
        self.assertEqual(dn.webhook_action("checkout.session.completed", "paid"), "paid")

    def test_completado_sin_pagar_no_hace_nada(self):
        self.assertIsNone(dn.webhook_action("checkout.session.completed", "unpaid"))

    def test_caducado(self):
        self.assertEqual(dn.webhook_action("checkout.session.expired", "unpaid"), "expired")

    def test_otros_eventos_se_ignoran(self):
        self.assertIsNone(dn.webhook_action("payment_intent.created", None))


class FakeOrders:
    """Un pedido en memoria que se procesa como el webhook (sin Firestore)."""

    def __init__(self, order):
        self.order = order
        self.supporter = False

    def handle_paid(self, uid, amount_total):
        decision = dn.paid_decision(self.order, uid, amount_total)
        if decision == "mark":
            self.order = {**self.order, "status": "paid"}
            self.supporter = True
        return decision


class PaidDecisionTest(unittest.TestCase):
    def test_marca_un_pedido_pendiente(self):
        order = {"uid": "u1", "amount": 5, "status": "pending"}
        self.assertEqual(dn.paid_decision(order, "u1", 500), "mark")

    def test_el_mismo_evento_dos_veces_solo_cuenta_una(self):
        fake = FakeOrders({"uid": "u1", "amount": 5, "status": "pending"})
        self.assertEqual(fake.handle_paid("u1", 500), "mark")
        self.assertEqual(fake.handle_paid("u1", 500), "already_paid")
        self.assertTrue(fake.supporter)
        self.assertEqual(fake.order["status"], "paid")

    def test_sin_pedido_no_hace_nada(self):
        self.assertEqual(dn.paid_decision(None, "u1", 500), "missing")

    def test_usuario_o_importe_que_no_cuadran(self):
        order = {"uid": "u1", "amount": 5, "status": "pending"}
        self.assertEqual(dn.paid_decision(order, "otro", 500), "mismatch")
        self.assertEqual(dn.paid_decision(order, "u1", 200), "mismatch")


if __name__ == "__main__":
    unittest.main()

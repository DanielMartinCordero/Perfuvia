"""Donaciones con Stripe Checkout (modo prueba).

Flujo
  1. La app llama a POST /donations de la API (api.py) con {"amountEur": 5}.
     create_donation() crea una sesión de Stripe Checkout, guarda el pedido
     en orders/{sessionId} con status "pending" y devuelve la URL de pago.
  2. La app abre esa URL: la página de pago es de Stripe (la tarjeta nunca
     pasa por Perfuvia).
  3. Al pagar, Stripe llama a stripeWebhook con el evento firmado
     checkout.session.completed. Solo entonces, en una transacción, el
     pedido pasa a "paid" y el usuario recibe supporter: true (insignia
     "Mecenas").

¿Por qué el webhook y no la página de "gracias" (success_url)? Esa URL la
puede abrir cualquiera a mano; el webhook va firmado con un secreto que solo
conocen Stripe y esta función, así que es la única prueba de que se pagó.

Las claves (STRIPE_SECRET_KEY y STRIPE_WEBHOOK_SECRET) son secretos de
Firebase (Secret Manager), nunca van en el código ni en .env:
  firebase functions:secrets:set STRIPE_SECRET_KEY

Las funciones de arriba son puras: se prueban en test_donations.py.
"""

import json
import os

import stripe
from firebase_admin import firestore
from firebase_functions import https_fn, options
from firebase_functions.params import SecretParam

STRIPE_SECRET_KEY = SecretParam("STRIPE_SECRET_KEY")
STRIPE_WEBHOOK_SECRET = SecretParam("STRIPE_WEBHOOK_SECRET")

ORDERS = "orders"
USERS = "users"

# Importes permitidos, en euros. El servidor solo acepta estos: el cliente
# no puede pedir pagar otra cantidad.
ALLOWED_AMOUNTS_EUR = (2, 5, 10)
CURRENCY = "eur"

# Web a la que vuelve Stripe tras pagar o cancelar (la app web usa rutas con #).
RETURN_URL = os.environ.get("DONATION_RETURN_URL", "https://perfuvia.com").rstrip("/")


# ---------- Funciones puras ----------


def parse_amount(body):
    """{"amountEur": 5} -> 5. None si no es uno de los importes permitidos."""
    if not isinstance(body, dict):
        return None
    amount = body.get("amountEur")
    # bool es un int en Python: True no puede colarse como 1 €
    if isinstance(amount, bool) or not isinstance(amount, int):
        return None
    return amount if amount in ALLOWED_AMOUNTS_EUR else None


def webhook_action(event_type, payment_status):
    """Qué hacer con un evento de Stripe: "paid", "expired" o None (nada)."""
    if event_type == "checkout.session.completed" and payment_status == "paid":
        return "paid"
    if event_type == "checkout.session.expired":
        return "expired"
    return None


def paid_decision(order, session_uid, amount_total):
    """Decide qué hacer con un pago confirmado, según el pedido guardado.

    - "missing": no hay pedido (la sesión no la creó Perfuvia): nada.
    - "already_paid": ya se procesó. Stripe reintenta los webhooks, así que
      el mismo evento puede llegar dos veces: la segunda no hace nada.
    - "mismatch": el usuario o el importe no cuadran con el pedido: nada.
    - "mark": marcar como pagado y dar la insignia.
    """
    if order is None:
        return "missing"
    if order.get("status") == "paid":
        return "already_paid"
    if order.get("uid") != session_uid or order.get("amount", 0) * 100 != amount_total:
        return "mismatch"
    return "mark"


def _log(severity, message, **fields):
    # Sin datos de pago ni claves: solo ids y estados.
    print(json.dumps({"severity": severity, "message": message, **fields}, ensure_ascii=False))


# ---------- Crear el pago (lo llama api.py) ----------


def create_donation(uid, amount_eur):
    """Crea la sesión de Checkout y el pedido. Devuelve la URL de pago.

    Lanza stripe.StripeError si Stripe falla (api.py lo convierte en 502).
    """
    session = stripe.checkout.Session.create(
        api_key=STRIPE_SECRET_KEY.value,
        mode="payment",
        line_items=[{
            "quantity": 1,
            "price_data": {
                "currency": CURRENCY,
                "unit_amount": amount_eur * 100,  # Stripe trabaja en céntimos
                "product_data": {"name": "Donación a Perfuvia"},
            },
        }],
        # Para saber en el webhook quién pagó
        client_reference_id=uid,
        metadata={"uid": uid},
        success_url=f"{RETURN_URL}/#/profile?donation=ok",
        cancel_url=f"{RETURN_URL}/#/profile?donation=cancelled",
    )

    # El ID del pedido es el de la sesión: el webhook lo encuentra directo
    firestore.client().collection(ORDERS).document(session.id).set({
        "uid": uid,
        "amount": amount_eur,
        "currency": CURRENCY,
        "status": "pending",
        "createdAt": firestore.SERVER_TIMESTAMP,
    })
    _log("INFO", "donation created", orderId=session.id, amount=amount_eur)
    return session.url


# ---------- Webhook de Stripe ----------


@https_fn.on_request(
    region="europe-southwest1",
    secrets=[STRIPE_WEBHOOK_SECRET],
    max_instances=2,
    timeout_sec=30,
    memory=options.MemoryOption.MB_256,
)
def stripeWebhook(req: https_fn.Request) -> https_fn.Response:  # noqa: N802 (nombre de la función)
    if req.method != "POST":
        return https_fn.Response(status=405)

    # La firma se comprueba sobre el cuerpo exacto que envió Stripe
    try:
        event = stripe.Webhook.construct_event(
            req.get_data(),
            req.headers.get("Stripe-Signature", ""),
            STRIPE_WEBHOOK_SECRET.value,
        )
    except (ValueError, stripe.SignatureVerificationError):
        _log("WARNING", "stripeWebhook: firma no válida")
        return https_fn.Response("Firma no válida", status=400)

    session = event["data"]["object"]
    action = webhook_action(event["type"], session.get("payment_status"))
    if action is None:
        # Otros eventos: se contesta 200 para que Stripe no los reintente
        return https_fn.Response(status=200)

    db = firestore.client()
    order_ref = db.collection(ORDERS).document(session["id"])

    if action == "paid":
        result = _mark_paid(db.transaction(), order_ref, db.collection(USERS),
                            session.get("client_reference_id"), session.get("amount_total"))
    else:
        result = _mark_expired(order_ref)

    _log("INFO", "stripeWebhook", type=event["type"], orderId=session["id"], result=result)
    return https_fn.Response(status=200)


@firestore.transactional
def _mark_paid(transaction, order_ref, users, session_uid, amount_total):
    """Pedido a "paid" e insignia, juntos o nada. Lee todo antes de escribir."""
    order_snap = order_ref.get(transaction=transaction)
    order = order_snap.to_dict() if order_snap.exists else None

    decision = paid_decision(order, session_uid, amount_total)
    if decision != "mark":
        return decision

    user_ref = users.document(order["uid"])
    user_snap = user_ref.get(transaction=transaction)

    transaction.update(order_ref, {"status": "paid", "paidAt": firestore.SERVER_TIMESTAMP})
    # Solo si el perfil existe: crear uno a medias rompería las reglas del perfil
    if user_snap.exists:
        transaction.update(user_ref, {"supporter": True, "supportedAt": firestore.SERVER_TIMESTAMP})
    return decision


def _mark_expired(order_ref):
    """La sesión caducó sin pagar. Solo cambia pedidos que sigan pendientes."""
    snap = order_ref.get()
    if not snap.exists or snap.get("status") != "pending":
        return "ignored"
    order_ref.update({"status": "expired"})
    return "expired"

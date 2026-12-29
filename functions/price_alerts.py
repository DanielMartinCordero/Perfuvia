"""Trigger `onPerfumePriceDrop`: avisa cuando baja el precio de un perfume.

Se ejecuta solo cada vez que cambia un documento perfumes/{perfumeId} (lo
dispara Firestore, nadie lo llama). Compara el mejor precio en stock de antes
y de después:

1. Si no ha bajado, termina sin leer nada más (la mayoría de cambios).
2. Si ha bajado, busca a los usuarios que tienen ese perfume en su lista de
   deseos (consulta collection group sobre todas las users/{uid}/wishlist).
3. Por cada deseo que cumpla should_notify():
   - guarda el aviso en users/{uid}/alerts (histórico),
   - apunta lastNotifiedPrice en el deseo (para no repetir el aviso),
   - manda la notificación push a los móviles de users/{uid}/devices.

Además, si está configurado, avisa al servidor WebSocket (server/) para que
quien esté viendo ese perfume en la app lo vea al momento (publish_live).

Las funciones de arriba son puras (sin Firestore): se prueban en
test_price_alerts.py.
"""

import json
import os
import urllib.request

from firebase_admin import exceptions, firestore, messaging
from firebase_functions import firestore_fn, options
from google.cloud.firestore_v1.base_query import FieldFilter

PERFUMES = "perfumes"
WISHLIST = "wishlist"
ALERTS = "alerts"
DEVICES = "devices"

# Canal de notificaciones de Android. Tiene que coincidir con el que declara
# la app (AndroidManifest.xml y PushService.channelId).
ANDROID_CHANNEL_ID = "price_drops"

# Como mucho se avisa a estos móviles por usuario (cada login guarda uno).
MAX_DEVICES = 10

# Si el servidor WebSocket tarda más que esto, se deja estar: es un extra.
LIVE_TIMEOUT_SEC = 3


def best_price(prices):
    """El precio más bajo en stock: (precio, tienda), o None si no hay.

    Igual que Perfume.bestOffer en la app: si una oferta no dice inStock,
    se da por disponible.
    """
    best = None
    for offer in prices or []:
        if not isinstance(offer, dict):
            continue
        price = offer.get("price")
        # bool es un int en Python: True no puede colarse como precio 1
        if isinstance(price, bool) or not isinstance(price, (int, float)) or price <= 0:
            continue
        if offer.get("inStock", True) is False:
            continue
        if best is None or price < best[0]:
            best = (float(price), offer.get("storeName") or "una tienda")
    return best


def should_notify(old_best, new_best, target, last_notified):
    """¿Hay que avisar a este usuario? Los tres son precios (float) o None.

    - El mejor precio tiene que haber bajado.
    - Si el usuario puso precio objetivo, el nuevo tiene que llegar a él.
    - Si ya se le avisó de un precio, el nuevo tiene que ser aún más bajo
      (si el precio sube y vuelve a bajar al mismo valor, no se repite).
    """
    if old_best is None or new_best is None or new_best >= old_best:
        return False
    if target is not None and new_best > target:
        return False
    if last_notified is not None and new_best >= last_notified:
        return False
    return True


def format_price(price):
    """59.9 -> "59,90" (formato español, siempre con dos decimales)."""
    return f"{price:.2f}".replace(".", ",")


def notification_body(name, price, store):
    return f"{name}: ahora {format_price(price)} € en {store}"


def publish_live(perfume_id, price, store):
    """Avisa al servidor WebSocket de la bajada. Devuelve True si lo aceptó.

    "Best effort": si no está configurado (WS_PUBLISH_URL y WS_PUBLISH_SECRET
    en el entorno) o falla, solo se registra y se sigue. Nunca impide la push.
    """
    url = os.environ.get("WS_PUBLISH_URL", "").rstrip("/")
    secret = os.environ.get("WS_PUBLISH_SECRET", "")
    if not url or not secret:
        return False

    body = json.dumps({
        "perfumeId": perfume_id,
        "event": {"type": "price_drop", "price": price, "storeName": store},
    }).encode("utf-8")
    request = urllib.request.Request(
        f"{url}/publish",
        data=body,
        method="POST",
        headers={"Content-Type": "application/json", "X-Publish-Secret": secret},
    )
    try:
        with urllib.request.urlopen(request, timeout=LIVE_TIMEOUT_SEC) as response:
            return 200 <= response.status < 300
    except Exception as error:  # noqa: BLE001 (cualquier fallo vale igual)
        _log("WARNING", "publish_live failed", perfumeId=perfume_id, error=str(error))
        return False


def _number(value):
    """Firestore puede devolver 50 (int) o 49.9 (float); otra cosa es None."""
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return float(value)


def _log(severity, message, **fields):
    # Sin tokens completos ni datos personales: solo contadores e ids.
    print(json.dumps({"severity": severity, "message": message, **fields}, ensure_ascii=False))


@firestore_fn.on_document_updated(
    document="perfumes/{perfumeId}",
    # La base de datos está en eur3 (multirregión Europa). La documentación
    # de Firebase recomienda europe-west1 como región de funciones más
    # cercana a eur3 (la misma que brandOfDay).
    region="europe-west1",
    max_instances=2,
    timeout_sec=60,
    memory=options.MemoryOption.MB_256,
)
def onPerfumePriceDrop(event: firestore_fn.Event) -> None:  # noqa: N802 (nombre de la función)
    perfume_id = event.params["perfumeId"]
    before = event.data.before.to_dict() if event.data.before else None
    after = event.data.after.to_dict() if event.data.after else None
    if not before or not after:
        return

    old = best_price(before.get("prices"))
    new = best_price(after.get("prices"))
    # Caso normal: el precio no ha bajado. Sale sin ninguna lectura más.
    if old is None or new is None or new[0] >= old[0]:
        return

    old_price = old[0]
    new_price, store = new
    name = after.get("name") or "Un perfume de tu lista"
    image_url = after.get("imageUrl") or ""

    # A quien lo esté viendo ahora mismo en la app (servidor WebSocket),
    # tenga o no el perfume en su lista
    live = publish_live(perfume_id, new_price, store)

    db = firestore.client()
    # Todos los deseos de este perfume, de todos los usuarios. Usa el índice
    # de collection group sobre wishlist.perfumeId (firestore.indexes.json).
    wishes = db.collection_group(WISHLIST).where(
        filter=FieldFilter("perfumeId", "==", perfume_id)
    ).stream()

    notified = sent = failed = removed = 0
    for wish in wishes:
        data = wish.to_dict() or {}
        if not should_notify(old_price, new_price, _number(data.get("targetPrice")),
                             _number(data.get("lastNotifiedPrice"))):
            continue

        user_ref = wish.reference.parent.parent  # users/{uid}
        if user_ref is None:
            continue

        # El aviso y lastNotifiedPrice en un batch: o se guardan los dos o
        # ninguno. Primero se guarda y luego se envía: si el trigger se
        # ejecuta dos veces con el mismo cambio, la segunda ya no avisa.
        batch = db.batch()
        batch.set(user_ref.collection(ALERTS).document(), {
            "perfumeId": perfume_id,
            "name": name,
            "imageUrl": image_url,
            "oldPrice": old_price,
            "newPrice": new_price,
            "storeName": store,
            "createdAt": firestore.SERVER_TIMESTAMP,
            "read": False,
        })
        batch.update(wish.reference, {"lastNotifiedPrice": new_price})
        batch.commit()
        notified += 1

        ok, ko, gone = _send_push(user_ref, perfume_id, name, new_price, store)
        sent += ok
        failed += ko
        removed += gone

    _log("INFO", "onPerfumePriceDrop", perfumeId=perfume_id, oldPrice=old_price,
         newPrice=new_price, notifiedUsers=notified, pushSent=sent,
         pushFailed=failed, tokensRemoved=removed, livePublished=live)


def _send_push(user_ref, perfume_id, name, price, store):
    """Envía la push a los móviles del usuario. Devuelve (ok, fallos, borrados)."""
    devices = list(user_ref.collection(DEVICES).limit(MAX_DEVICES).stream())
    if not devices:
        return 0, 0, 0
    tokens = [doc.id for doc in devices]  # el ID del documento es el token

    message = messaging.MulticastMessage(
        tokens=tokens,
        notification=messaging.Notification(
            title="Ha bajado de precio",
            body=notification_body(name, price, store),
        ),
        # Lo que lee la app al tocar la notificación para abrir el perfume
        data={"type": "price_drop", "perfumeId": perfume_id},
        android=messaging.AndroidConfig(
            priority="high",
            notification=messaging.AndroidNotification(channel_id=ANDROID_CHANNEL_ID),
        ),
    )
    response = messaging.send_each_for_multicast(message)

    # Tokens que ya no sirven (app desinstalada, token caducado o mal
    # formado): se borran para no volver a intentarlo.
    removed = 0
    for token, result in zip(tokens, response.responses):
        if result.success:
            continue
        if isinstance(result.exception, (messaging.UnregisteredError, exceptions.InvalidArgumentError)):
            user_ref.collection(DEVICES).document(token).delete()
            removed += 1
        else:
            _log("WARNING", "push failed", perfumeId=perfume_id,
                 token=f"...{token[-6:]}", error=str(result.exception))

    return response.success_count, response.failure_count, removed

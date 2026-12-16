"""Cloud Function `api`: API HTTP + JSON de valoraciones de perfumes.

Rutas
  GET    /health                  estado de la función y de Firestore
  GET    /perfumes/{id}/rating    media y nº de votos (público)
  POST   /perfumes/{id}/rating    votar {"stars": 1..5} (usuario registrado)
  DELETE /perfumes/{id}/rating    retirar mi voto (usuario registrado)
  POST   /donations               donar {"amountEur": 2|5|10}: devuelve la
                                  URL de pago de Stripe (ver donations.py)

Respuestas en JSON; los errores son {"error": "mensaje"}.

Datos en Firestore (ver ratings.py):
  ratings/{perfumeId}               {count, sum, updatedAt}
  ratings/{perfumeId}/votes/{uid}   {stars, updatedAt}

Votar lee el agregado y el voto anterior y escribe los dos dentro de una
transacción: si dos personas votan a la vez, Firestore repite la que llegue
tarde con los datos nuevos y no se pierde ningún voto. El modo ?mode=unsafe
hace lo mismo sin transacción, solo para enseñar en la prueba de carga
(tools/load) que sin ella sí se pierden votos.
"""

import json
import os
import re
import threading
import time
from datetime import datetime, timezone

import stripe
from firebase_admin import app_check, auth, firestore
from firebase_functions import https_fn, options

import donations
import rate_limit
import ratings

RATINGS = "ratings"
VOTES = "votes"
PERFUMES = "perfumes"

# App Check obligatorio salvo que se apague a mano (API_REQUIRE_APP_CHECK=0 en
# functions/.env), por ejemplo para lanzar la prueba de carga desde un script.
REQUIRE_APP_CHECK = os.environ.get("API_REQUIRE_APP_CHECK", "1") != "0"

# El modo sin transacción solo existe si se activa a propósito.
ALLOW_UNSAFE_MODE = os.environ.get("ALLOW_UNSAFE_MODE") == "1"

# Votos (o cambios de voto) por usuario y minuto. Más bajo que el límite de
# nearbyStores: nadie valora más de 5 perfumes por minuto con sentido.
VOTES_PER_MINUTE = 5

# Intentos de donación por usuario y minuto (cada uno crea una sesión de pago).
DONATIONS_PER_MINUTE = 3

# Intentos de una transacción antes de rendirse. Con 50 votos a la vez sobre
# el mismo perfume hay muchos choques: los 5 de serie se quedan cortos.
TX_MAX_ATTEMPTS = 20

# Webs que pueden llamar a la API desde el navegador (CORS).
ALLOWED_ORIGINS = {
    "https://perfuvia.com",
    "https://www.perfuvia.com",
    "https://perfumedex.com",
    "https://www.perfumedex.com",
    "https://parfumdex.web.app",
    "https://parfumdex.firebaseapp.com",
}
# flutter run -d chrome usa un puerto distinto cada vez.
_LOCALHOST = re.compile(r"^http://(localhost|127\.0\.0\.1)(:\d+)?$")

# ---------- Estado en memoria de esta copia de la función ----------
# concurrency=40: una copia atiende hasta 40 peticiones a la vez en hilos
# distintos, así que estos diccionarios se tocan siempre con el candado puesto.
_lock = threading.Lock()
# Votos y donaciones recientes de cada usuario (ver rate_limit.py).
_recent_votes = {}
_recent_donations = {}
# IDs de perfumes que ya sabemos que existen: el catálogo no cambia, así que
# solo se lee el perfume la primera vez. Tope para que no crezca sin fin.
_known_perfumes = set()
_MAX_KNOWN_PERFUMES = 5000


class ApiError(Exception):
    """Error que se devuelve tal cual al cliente: código HTTP y mensaje."""

    def __init__(self, status, message, headers=None):
        super().__init__(message)
        self.status = status
        self.message = message
        self.headers = headers or {}


@https_fn.on_request(
    region="europe-southwest1",
    # Como mucho 2 copias, cada una con hasta 40 peticiones a la vez (80 en
    # total). Más que eso espera o recibe un 429 de Google, no más factura.
    max_instances=2,
    concurrency=40,
    # concurrency > 1 obliga a tener al menos 1 CPU entera.
    cpu=1,
    timeout_sec=30,
    memory=options.MemoryOption.MB_512,
    # Clave de Stripe para crear los pagos (Secret Manager, no va en el código)
    secrets=[donations.STRIPE_SECRET_KEY],
)
def api(req: https_fn.Request) -> https_fn.Response:
    started = time.monotonic()
    origin = req.headers.get("Origin", "")
    path = _route_path(req.path)

    try:
        if req.method == "OPTIONS":
            # Pregunta previa del navegador (preflight): solo cabeceras.
            status, body, extra = 204, None, {}
        else:
            status, body, extra = _dispatch(req, path)
    except ApiError as error:
        status, body, extra = error.status, {"error": error.message}, error.headers
    except Exception as error:  # noqa: BLE001 (cualquier fallo inesperado)
        # Solo el tipo del error: el mensaje podría llevar datos de la petición.
        _log("ERROR", req.method, path, 500, started, error=type(error).__name__)
        return _response(500, {"error": "Error interno."}, origin, {})

    _log("WARNING" if status >= 500 else "INFO", req.method, path, status, started)
    return _response(status, body, origin, extra)


def _route_path(path):
    """Quita el prefijo /api si la petición llega por un rewrite de Hosting."""
    path = path or "/"
    if path == "/api" or path.startswith("/api/"):
        path = path[len("/api"):] or "/"
    return path


def _dispatch(req, path):
    """Elige la ruta. Devuelve (código, cuerpo JSON, cabeceras extra)."""
    if path.rstrip("/") == "/health":
        if req.method != "GET":
            raise ApiError(405, "Método no permitido.")
        return _health()

    if path.rstrip("/") == "/donations":
        if req.method != "POST":
            raise ApiError(405, "Método no permitido.")
        return 200, _donate(req), {}

    perfume_id = ratings.parse_rating_path(path)
    if perfume_id is None:
        if path.startswith("/perfumes/"):
            raise ApiError(400, "ID de perfume no válido.")
        raise ApiError(404, "Ruta no encontrada.")

    if req.method == "GET":
        return 200, _get_rating(perfume_id), {}
    if req.method == "POST":
        return 200, _vote(req, perfume_id), {}
    if req.method == "DELETE":
        return 200, _unvote(req, perfume_id), {}
    raise ApiError(405, "Método no permitido.")


# ---------- Rutas ----------


def _health():
    """Comprueba que Firestore responde con la lectura más barata posible:
    un documento que puede no existir (leerlo cuesta 1 lectura igual)."""
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    try:
        firestore.client().collection(RATINGS).document("_health").get(timeout=3)
    except Exception:  # noqa: BLE001
        return 503, {"status": "degraded", "time": now, "firestore": "error"}, {}
    return 200, {"status": "ok", "time": now, "firestore": "ok"}, {}


def _get_rating(perfume_id):
    snap = firestore.client().collection(RATINGS).document(perfume_id).get()
    return ratings.public_rating(perfume_id, snap.to_dict() if snap.exists else None)


def _vote(req, perfume_id):
    uid = _check_caller(req)
    stars = ratings.parse_stars(req.get_json(silent=True))
    if stars is None:
        raise ApiError(400, 'Se esperaba {"stars": n} con n entero de 1 a 5.')

    unsafe = req.args.get("mode") == "unsafe"
    if unsafe and not ALLOW_UNSAFE_MODE:
        raise ApiError(403, "El modo unsafe está desactivado.")

    db = firestore.client()
    _check_perfume_exists(db, perfume_id)
    agg_ref = db.collection(RATINGS).document(perfume_id)
    vote_ref = agg_ref.collection(VOTES).document(uid)

    if unsafe:
        aggregate = _vote_unsafe(agg_ref, vote_ref, stars)
    else:
        aggregate = _run_tx(_vote_tx, db, agg_ref, vote_ref, stars)

    result = ratings.public_rating(perfume_id, aggregate)
    result["myVote"] = stars
    return result


def _unvote(req, perfume_id):
    uid = _check_caller(req)
    db = firestore.client()
    agg_ref = db.collection(RATINGS).document(perfume_id)
    vote_ref = agg_ref.collection(VOTES).document(uid)
    aggregate = _run_tx(_unvote_tx, db, agg_ref, vote_ref)
    result = ratings.public_rating(perfume_id, aggregate)
    result["myVote"] = None
    return result


def _donate(req):
    uid = _check_caller(req, _recent_donations, DONATIONS_PER_MINUTE,
                        action="donar", too_many="Demasiados intentos seguidos. Espera un minuto.")
    amount = donations.parse_amount(req.get_json(silent=True))
    if amount is None:
        raise ApiError(400, 'Se esperaba {"amountEur": 2, 5 o 10}.')
    try:
        url = donations.create_donation(uid, amount)
    except stripe.StripeError as error:
        _log("ERROR", "POST", "/donations", 502, time.monotonic(), error=type(error).__name__)
        raise ApiError(502, "No se pudo iniciar el pago. Inténtalo más tarde.") from None
    return {"url": url}


# ---------- Comprobaciones antes de escribir ----------


def _check_caller(req, recent=None, max_calls=VOTES_PER_MINUTE, action="votar",
                  too_many="Demasiados votos seguidos. Espera un minuto."):
    """Comprueba quién llama, en orden, y devuelve su uid.

    1. Token de Firebase Auth válido.  2. No es invitado (anónimo).
    3. Token de App Check (que viene de la app).  4. Límite por minuto
    (votos por defecto; las donaciones pasan su propio contador).
    Todo esto va antes de tocar Firestore: rechazar no cuesta lecturas.
    """
    if recent is None:
        recent = _recent_votes
    header = req.headers.get("Authorization", "")
    if not header.startswith("Bearer "):
        raise ApiError(401, "Falta el token de sesión.")
    try:
        decoded = auth.verify_id_token(header[len("Bearer "):])
    except Exception:  # noqa: BLE001 (caducado, mal firmado, de otro proyecto...)
        raise ApiError(401, "Token de sesión no válido.") from None

    if decoded.get("firebase", {}).get("sign_in_provider") == "anonymous":
        raise ApiError(401, f"Crea una cuenta para {action}.")

    if REQUIRE_APP_CHECK:
        app_check_token = req.headers.get("X-Firebase-AppCheck", "")
        if not app_check_token:
            raise ApiError(401, "Falta el token de App Check.")
        try:
            app_check.verify_token(app_check_token)
        except Exception:  # noqa: BLE001
            raise ApiError(401, "Token de App Check no válido.") from None

    uid = decoded["uid"]
    with _lock:
        allowed = rate_limit.allow_call(recent, uid, time.monotonic(), max_calls=max_calls)
    if not allowed:
        raise ApiError(429, too_many, {"Retry-After": "60"})
    return uid


def _check_perfume_exists(db, perfume_id):
    with _lock:
        if perfume_id in _known_perfumes:
            return
    if not db.collection(PERFUMES).document(perfume_id).get().exists:
        raise ApiError(404, "Ese perfume no existe.")
    with _lock:
        if len(_known_perfumes) >= _MAX_KNOWN_PERFUMES:
            _known_perfumes.clear()
        _known_perfumes.add(perfume_id)


# ---------- Escrituras ----------


def _run_tx(tx_function, db, *args):
    """Lanza una transacción con más intentos de los de serie.

    Si se agotan (demasiada gente votando el mismo perfume a la vez) se
    devuelve 503 con Retry-After para que el cliente lo intente luego.
    """
    try:
        return tx_function(db.transaction(max_attempts=TX_MAX_ATTEMPTS), *args)
    except ValueError:
        # La librería lanza ValueError al agotar los intentos.
        raise ApiError(503, "Mucho tráfico en este perfume. Reinténtalo.", {"Retry-After": "1"}) from None


@firestore.transactional
def _vote_tx(transaction, agg_ref, vote_ref, stars):
    # En una transacción se lee todo antes de escribir nada.
    agg_snap = agg_ref.get(transaction=transaction)
    vote_snap = vote_ref.get(transaction=transaction)
    previous = vote_snap.get("stars") if vote_snap.exists else None

    aggregate = ratings.apply_vote(agg_snap.to_dict() if agg_snap.exists else None, previous, stars)
    transaction.set(agg_ref, {**aggregate, "updatedAt": firestore.SERVER_TIMESTAMP})
    transaction.set(vote_ref, {"stars": stars, "updatedAt": firestore.SERVER_TIMESTAMP})
    return aggregate


@firestore.transactional
def _unvote_tx(transaction, agg_ref, vote_ref):
    agg_snap = agg_ref.get(transaction=transaction)
    vote_snap = vote_ref.get(transaction=transaction)
    current = agg_snap.to_dict() if agg_snap.exists else None
    if not vote_snap.exists:
        # No había voto: no se escribe nada.
        return ratings.remove_vote(current, None)

    aggregate = ratings.remove_vote(current, vote_snap.get("stars"))
    transaction.set(agg_ref, {**aggregate, "updatedAt": firestore.SERVER_TIMESTAMP})
    transaction.delete(vote_ref)
    return aggregate


def _vote_unsafe(agg_ref, vote_ref, stars):
    """Lo mismo que _vote_tx SIN transacción: leer, esperar, escribir.

    La pausa de 0,3 s agranda el hueco entre leer y escribir: si otro voto
    escribe en medio, este lo pisa con datos viejos y ese voto se pierde.
    """
    agg_snap = agg_ref.get()
    vote_snap = vote_ref.get()
    previous = vote_snap.get("stars") if vote_snap.exists else None
    time.sleep(0.3)
    aggregate = ratings.apply_vote(agg_snap.to_dict() if agg_snap.exists else None, previous, stars)
    agg_ref.set({**aggregate, "updatedAt": firestore.SERVER_TIMESTAMP})
    vote_ref.set({"stars": stars, "updatedAt": firestore.SERVER_TIMESTAMP})
    return aggregate


# ---------- Respuesta y logs ----------


def _cors_headers(origin):
    headers = {"Vary": "Origin"}
    if origin in ALLOWED_ORIGINS or _LOCALHOST.match(origin):
        headers.update({
            "Access-Control-Allow-Origin": origin,
            "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
            "Access-Control-Allow-Headers": "Authorization, Content-Type, X-Firebase-AppCheck",
            "Access-Control-Max-Age": "3600",
        })
    return headers


def _response(status, body, origin, extra_headers):
    headers = {**_cors_headers(origin), **extra_headers}
    if body is None:
        return https_fn.Response(status=status, headers=headers)
    return https_fn.Response(
        json.dumps(body, ensure_ascii=False),
        status=status,
        headers=headers,
        content_type="application/json; charset=utf-8",
    )


def _log(severity, method, path, status, started, **extra):
    """Una línea JSON por petición: Cloud Logging la entiende y se puede
    filtrar por severity o status. Nunca se escriben tokens ni cuerpos."""
    entry = {
        "severity": severity,
        "method": method,
        "path": path,
        "status": status,
        "ms": round((time.monotonic() - started) * 1000),
        **extra,
    }
    print(json.dumps(entry))

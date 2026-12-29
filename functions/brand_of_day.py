"""Función programada `brandOfDay`: elige la marca del día.

Cada día a las 06:00 (hora de Madrid) cuenta los perfumes de cada marca,
elige una al azar y la guarda en highlights/today, que la app enseña arriba
del catálogo:

    {brand, date: "YYYY-MM-DD", perfumeCount, recent: [7 últimas], updatedAt}

El sorteo no es uniforme: cada marca pesa la raíz cuadrada de sus perfumes.
Así las marcas grandes salen más a menudo, pero sin acaparar (una marca con
100 perfumes pesa 10, no 100). No se repite ninguna de los últimos 7 días y
se descartan las de menos de 3 perfumes (la fila de la tarjeta quedaría
casi vacía).

Las funciones de arriba son puras (sin Firestore): se prueban en
test_brand_of_day.py con un generador aleatorio con semilla.
"""

import json
import math
import random
from collections import Counter
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

from firebase_admin import firestore
from firebase_functions import options, scheduler_fn

MADRID = ZoneInfo("Europe/Madrid")

# Una marca necesita al menos estos perfumes para poder salir.
MIN_PERFUMES = 3

# Marcas recientes que no se repiten (una semana).
RECENT_DAYS = 7

PERFUMES = "perfumes"
HIGHLIGHT_DOC = ("highlights", "today")


def count_by_brand(brands):
    """{marca: nº de perfumes}. Ignora marcas vacías o que no son texto."""
    return Counter(b.strip() for b in brands if isinstance(b, str) and b.strip())


def pick_brand(counts, recent, rng):
    """Elige una marca de `counts` ({marca: nº}) o None si no hay ninguna.

    recent: marcas de los últimos días, que no pueden repetir.
    rng:    un random.Random. En los tests lleva semilla para que el
            resultado sea siempre el mismo.

    Si al quitar las recientes no queda ninguna (catálogo muy pequeño), se
    permite repetir antes que dejar el día sin marca.
    """
    eligible = {b: n for b, n in counts.items() if n >= MIN_PERFUMES}
    candidates = sorted(b for b in eligible if b not in set(recent))
    if not candidates:
        candidates = sorted(eligible)
    if not candidates:
        return None
    # sorted(): el orden del diccionario no debe influir en el sorteo
    weights = [math.sqrt(eligible[b]) for b in candidates]
    return rng.choices(candidates, weights=weights, k=1)[0]


def update_recent(recent, brand, keep=RECENT_DAYS):
    """La marca nueva delante y las anteriores detrás, sin repetir, como
    mucho `keep`."""
    return ([brand] + [b for b in recent if b != brand])[:keep]


def madrid_date(now_utc):
    """Fecha 'YYYY-MM-DD' en Madrid. A las 06:00 de Madrid todavía es el día
    anterior en UTC durante parte del año, así que no vale la fecha UTC."""
    return now_utc.astimezone(MADRID).strftime("%Y-%m-%d")


def previous_recent(current_doc, today):
    """Marcas recientes de las que partir, según el documento actual.

    Si el documento ya es de hoy (alguien forzó la ejecución a mano), la
    marca de hoy se sustituye: se quita del principio de la lista para no
    contarla dos veces.
    """
    if not current_doc:
        return []
    recent = [b for b in current_doc.get("recent", []) if isinstance(b, str)]
    if current_doc.get("date") == today and recent:
        return recent[1:]
    return recent


# ---------- La función programada ----------


@scheduler_fn.on_schedule(
    # Todos los días a las 06:00, hora de Madrid (cambia sola con el horario
    # de verano).
    schedule="0 6 * * *",
    timezone=scheduler_fn.Timezone("Europe/Madrid"),
    # Cloud Scheduler no existe en europe-southwest1 (Madrid): la más cercana
    # que lo tiene es europe-west1 (Bélgica). Firestore se lee igual.
    region="europe-west1",
    max_instances=1,
    timeout_sec=120,
    memory=options.MemoryOption.MB_256,
    # Si falla (p. ej. Firestore no responde), un reintento.
    retry_count=1,
)
def brandOfDay(event: scheduler_fn.ScheduledEvent) -> None:  # noqa: N802 (nombre de la función)
    db = firestore.client()

    # select(["brand"]): Firestore devuelve solo ese campo, no el documento
    # entero (precios, notas...). Cuesta igual (1 lectura por perfume) pero
    # baja mucho menos datos.
    docs = db.collection(PERFUMES).select(["brand"]).stream()
    counts = count_by_brand(doc.get("brand") for doc in docs)

    today = madrid_date(datetime.now(timezone.utc))
    ref = db.collection(HIGHLIGHT_DOC[0]).document(HIGHLIGHT_DOC[1])
    snap = ref.get()
    recent = previous_recent(snap.to_dict() if snap.exists else None, today)

    brand = pick_brand(counts, recent, random.Random())
    if brand is None:
        print(json.dumps({"severity": "WARNING", "message": "brandOfDay: no hay marcas elegibles"}))
        return

    ref.set({
        "brand": brand,
        "date": today,
        "perfumeCount": counts[brand],
        "recent": update_recent(recent, brand),
        "updatedAt": firestore.SERVER_TIMESTAMP,
    })
    print(json.dumps({"severity": "INFO", "message": f"brandOfDay {today}: {brand}"}, ensure_ascii=False))

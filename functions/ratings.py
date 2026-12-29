
"""Valoraciones de perfumes (1 a 5 estrellas): lógica pura.

Sin Firestore ni red, así se prueba sin emulador (ver test_ratings.py).
api.py la usa dentro de las transacciones.

Cada perfume tiene un documento agregado ratings/{perfumeId}:
    {"count": nº de votos, "sum": suma de estrellas}
y un voto por usuario en ratings/{perfumeId}/votes/{uid}: {"stars": n}.
Guardar la suma (y no la media) permite cambiar un voto sin releer todos:
se resta el voto anterior y se suma el nuevo.
"""

import re

MIN_STARS = 1
MAX_STARS = 5

# Por debajo de estos votos no se publica ni la media ni el número: con 2 o 3
# votos la media no dice nada. La app usa el mismo valor
# (PerfumeRating.minVotesToShow).
MIN_VOTES_TO_SHOW = 10

# Mismo tope que usan las reglas para los IDs de perfume.
MAX_ID_LENGTH = 100

# /perfumes/<id>/rating. El ID no puede llevar "/".
_RATING_PATH = re.compile(r"^/perfumes/([^/]+)/rating/?$")


def parse_stars(body):
    """Devuelve las estrellas del cuerpo {"stars": n} o None si no valen.

    Solo se acepta un entero de 1 a 5. En Python True es un int (vale 1), así
    que se descarta aparte; 4.0 o "4" tampoco valen.
    """
    if not isinstance(body, dict):
        return None
    stars = body.get("stars")
    if isinstance(stars, bool) or not isinstance(stars, int):
        return None
    if stars < MIN_STARS or stars > MAX_STARS:
        return None
    return stars


def parse_rating_path(path):
    """Saca el ID del perfume de '/perfumes/<id>/rating', o None.

    Firestore no admite '.' ni '..' como ID de documento: se rechazan aquí
    para devolver un 400 claro en vez de un error interno.
    """
    if not isinstance(path, str):
        return None
    match = _RATING_PATH.match(path)
    if match is None:
        return None
    perfume_id = match.group(1)
    if perfume_id in (".", "..") or len(perfume_id) > MAX_ID_LENGTH:
        return None
    return perfume_id


def _clean(aggregate):
    """count y sum del agregado, con 0 si el documento aún no existe."""
    aggregate = aggregate or {}
    return int(aggregate.get("count", 0)), int(aggregate.get("sum", 0))


def apply_vote(aggregate, previous, new):
    """Nuevo agregado tras votar `new` estrellas.

    previous: el voto anterior de ese usuario, o None si es su primer voto.
    Primer voto: un voto más y se suma. Cambio de voto: mismo número de
    votos, se quita el anterior y se pone el nuevo.
    """
    count, total = _clean(aggregate)
    if previous is None:
        return {"count": count + 1, "sum": total + new}
    return {"count": count, "sum": total - previous + new}


def remove_vote(aggregate, previous):
    """Nuevo agregado tras retirar el voto `previous` (None = no había).

    Nunca baja de 0, aunque los datos estuvieran mal.
    """
    count, total = _clean(aggregate)
    if previous is None:
        return {"count": count, "sum": total}
    count = max(count - 1, 0)
    total = max(total - previous, 0) if count > 0 else 0
    return {"count": count, "sum": total}


def public_rating(perfume_id, aggregate):
    """Lo que ve el cliente: media con 2 decimales y nº de votos (sin sum).

    Con menos de MIN_VOTES_TO_SHOW votos, average y count van a None y
    enoughVotes a False: la app enseña "aún hay pocas valoraciones".
    """
    count, total = _clean(aggregate)
    if count < MIN_VOTES_TO_SHOW:
        return {"perfumeId": perfume_id, "average": None, "count": None, "enoughVotes": False}
    return {
        "perfumeId": perfume_id,
        "average": round(total / count, 2),
        "count": count,
        "enoughVotes": True,
    }

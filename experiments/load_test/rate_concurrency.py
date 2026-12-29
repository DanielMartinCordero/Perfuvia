"""Prueba de concurrencia de la API de valoraciones (experimento).

N usuarios de prueba (loadtest01..NN@perfuvia.test) votan el MISMO perfume a
la vez y luego se compara lo que dice Firestore con lo esperado.

Modo normal (con transacción), dos fases:
  safe    cada usuario vota 1..5 en ciclo (con 50: count 50, suma 150)
  repeat  todos cambian su voto a 5 (count sigue en 50, suma 250)
Modo --unsafe (sin transacción, ?mode=unsafe), una fase:
  unsafe  como safe; se espera que se pierdan votos

Antes de cada fase se borran los votos de los usuarios de prueba en ese
perfume y se recalcula el agregado con los votos reales. Entre fases se
espera --pause segundos (120 por defecto) para no juntar escrituras en el
mismo minuto: las alertas de Monitoring del proyecto miden escrituras por
segundo y, si saltan, cortan la facturación.

Con --cleanup, al terminar se borran los votos de prueba (y el agregado si
no quedan votos reales) y los usuarios de prueba de Authentication.

Uso (ver README.md):
  python rate_concurrency.py --url https://.../api --perfume <id> [--n 50]
                             [--unsafe] [--pause 120] [--cleanup]
"""

import argparse
import asyncio
import os
import random
import statistics
import sys
import time
from datetime import date
from pathlib import Path

import firebase_admin
import httpx
from firebase_admin import auth, firestore

SIGN_IN_URL = "https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken"
MAX_ATTEMPTS = 5
RESULTS_DIR = Path(__file__).resolve().parent / "results"

# Lotes pequeños al borrar votos y usuarios, con una pausa entre lotes.
BATCH_SIZE = 10
BATCH_PAUSE_SEC = 1


def test_uid(i):
    return f"loadtest{i:02d}"


# ---------- Usuarios y tokens ----------


def ensure_users(n):
    """Crea los usuarios de prueba que falten (sin contraseña: entran con
    custom token, que solo puede generar quien tiene la cuenta de servicio)."""
    for i in range(1, n + 1):
        uid = test_uid(i)
        try:
            auth.get_user(uid)
        except auth.UserNotFoundError:
            auth.create_user(uid=uid, email=f"{uid}@perfuvia.test")


async def get_id_token(client, api_key, uid):
    """Custom token (Admin SDK) -> ID token, igual que haría la app al entrar."""
    custom = auth.create_custom_token(uid).decode()
    resp = await client.post(
        SIGN_IN_URL,
        params={"key": api_key},
        json={"token": custom, "returnSecureToken": True},
    )
    resp.raise_for_status()
    return resp.json()["idToken"]


# ---------- Peticiones ----------


async def warm_up(client, url):
    """Unas llamadas a /health para despertar la función (arranque en frío)."""
    for _ in range(10):
        try:
            resp = await client.get(f"{url}/health")
            if resp.status_code == 200:
                return
        except httpx.HTTPError:
            pass
        await asyncio.sleep(2)
    sys.exit("La API no responde 200 en /health.")


async def vote(client, url, perfume_id, token, stars, unsafe, start):
    """Un voto con reintentos (backoff exponencial) en 429, 5xx y errores de red.

    Devuelve (status final, ms, reintentos)."""
    endpoint = f"{url}/perfumes/{perfume_id}/rating"
    params = {"mode": "unsafe"} if unsafe else None
    headers = {"Authorization": f"Bearer {token}"}
    await start.wait()  # todos salen a la vez
    began = time.perf_counter()
    status = None
    for attempt in range(MAX_ATTEMPTS):
        try:
            resp = await client.post(endpoint, params=params, headers=headers, json={"stars": stars})
            status = resp.status_code
            if status < 500 and status != 429:
                break
            wait = float(resp.headers.get("Retry-After", 0) or 0)
        except httpx.HTTPError:
            status, wait = "network", 0
        if attempt < MAX_ATTEMPTS - 1:
            backoff = 0.3 * 2**attempt + random.uniform(0, 0.3)
            await asyncio.sleep(min(max(wait, backoff), 5))
    return status, (time.perf_counter() - began) * 1000, attempt


async def run_phase(client, url, perfume_id, tokens, stars_for, unsafe):
    start = asyncio.Event()
    tasks = [
        asyncio.create_task(vote(client, url, perfume_id, token, stars_for(i), unsafe, start))
        for i, token in enumerate(tokens)
    ]
    await asyncio.sleep(0.1)
    began = time.perf_counter()
    start.set()
    results = await asyncio.gather(*tasks)
    return results, time.perf_counter() - began


# ---------- Firestore (Admin SDK) ----------


def read_state(db, perfume_id):
    """Agregado guardado, y la verdad recalculada a partir de los votos."""
    agg_ref = db.collection("ratings").document(perfume_id)
    snap = agg_ref.get()
    aggregate = snap.to_dict() if snap.exists else {}
    votes = [v.to_dict().get("stars", 0) for v in agg_ref.collection("votes").stream()]
    return {
        "count": aggregate.get("count", 0),
        "sum": aggregate.get("sum", 0),
        "real_count": len(votes),
        "real_sum": sum(votes),
    }


def reset(db, perfume_id, n, delete_if_empty=False):
    """Borra los votos de los usuarios de prueba (en lotes pequeños) y deja
    el agregado igual a la suma de los votos que quedan (los de usuarios
    reales). Con delete_if_empty, si no queda ninguno se borra el agregado:
    el perfume queda como si nadie hubiera votado."""
    agg_ref = db.collection("ratings").document(perfume_id)
    uids = [test_uid(i) for i in range(1, n + 1)]
    for start in range(0, len(uids), BATCH_SIZE):
        batch = db.batch()
        for uid in uids[start:start + BATCH_SIZE]:
            batch.delete(agg_ref.collection("votes").document(uid))
        batch.commit()
        time.sleep(BATCH_PAUSE_SEC)
    votes = [v.to_dict().get("stars", 0) for v in agg_ref.collection("votes").stream()]
    if delete_if_empty and not votes:
        agg_ref.delete()
    else:
        agg_ref.set({"count": len(votes), "sum": sum(votes), "updatedAt": firestore.SERVER_TIMESTAMP})
    return len(votes), sum(votes)


def delete_users(n):
    """Borra los usuarios de prueba de Authentication, en lotes pequeños."""
    uids = [test_uid(i) for i in range(1, n + 1)]
    for start in range(0, len(uids), BATCH_SIZE):
        auth.delete_users(uids[start:start + BATCH_SIZE])
        time.sleep(BATCH_PAUSE_SEC)


# ---------- Informe ----------


def summarize(name, results, seconds, base, expected_votes, state):
    statuses = [r[0] for r in results]
    ms = sorted(r[1] for r in results)
    ok = sum(1 for s in statuses if s == 200)
    exp_count = base[0] + len(expected_votes)
    exp_sum = base[1] + sum(expected_votes)
    good = state["count"] == exp_count and state["sum"] == exp_sum
    return {
        "phase": name,
        "requests": len(results),
        "ok": ok,
        "errors": len(results) - ok,
        "retries": sum(r[2] for r in results),
        "p50 ms": round(statistics.median(ms)),
        "p95 ms": round(ms[int(len(ms) * 0.95) - 1]),
        "total s": round(seconds, 1),
        "expected count/sum": f"{exp_count}/{exp_sum}",
        "stored count/sum": f"{state['count']}/{state['sum']}",
        "votes in Firestore": f"{state['real_count']}/{state['real_sum']}",
        "result": "OK" if good else "LOST UPDATES",
    }


def mode_name(args):
    return "unsafe (no transaction)" if args.unsafe else "safe (transaction)"


def to_markdown(rows, args):
    cols = list(rows[0].keys())
    lines = [
        f"# Load test {date.today().isoformat()} ({mode_name(args)})",
        "",
        f"- URL: `{args.url}`",
        f"- Perfume: `{args.perfume}`",
        f"- Concurrent users: {args.n}",
        "",
        "| " + " | ".join(cols) + " |",
        "|" + "---|" * len(cols),
    ]
    for row in rows:
        lines.append("| " + " | ".join(str(row[c]) for c in cols) + " |")
    return "\n".join(lines) + "\n"


async def main(args):
    api_key = os.environ.get("FIREBASE_WEB_API_KEY")
    if not api_key:
        sys.exit("Falta FIREBASE_WEB_API_KEY en el entorno.")
    if not os.environ.get("GOOGLE_APPLICATION_CREDENTIALS"):
        sys.exit("Falta GOOGLE_APPLICATION_CREDENTIALS (ruta a la cuenta de servicio).")

    firebase_admin.initialize_app()
    db = firestore.client()
    url = args.url.rstrip("/")
    n = args.n

    print(f"Preparando {n} usuarios de prueba...")
    ensure_users(n)
    limits = httpx.Limits(max_connections=n + 10)
    async with httpx.AsyncClient(timeout=30, limits=limits) as client:
        tokens = await asyncio.gather(*(get_id_token(client, api_key, test_uid(i)) for i in range(1, n + 1)))
        await warm_up(client, url)

        rows = []
        base = reset(db, args.perfume, n)
        cycle_votes = [i % 5 + 1 for i in range(n)]

        if args.unsafe:
            print("Fase unsafe...")
            results, secs = await run_phase(client, url, args.perfume, tokens, lambda i: cycle_votes[i], True)
            rows.append(summarize("unsafe", results, secs, base, cycle_votes, read_state(db, args.perfume)))
        else:
            print("Fase safe...")
            results, secs = await run_phase(client, url, args.perfume, tokens, lambda i: cycle_votes[i], False)
            rows.append(summarize("safe", results, secs, base, cycle_votes, read_state(db, args.perfume)))

            print(f"Pausa de {args.pause} s...")
            await asyncio.sleep(args.pause)
            print("Fase repeat...")
            results, secs = await run_phase(client, url, args.perfume, tokens, lambda i: 5, False)
            rows.append(summarize("repeat", results, secs, base, [5] * n, read_state(db, args.perfume)))

    if args.cleanup:
        print(f"Pausa de {args.pause} s antes de limpiar...")
        await asyncio.sleep(args.pause)
        reset(db, args.perfume, n, delete_if_empty=True)
        delete_users(n)
        print("Votos y usuarios de prueba borrados.")

    report = to_markdown(rows, args)
    print()
    print(report)
    name = "unsafe" if args.unsafe else "safe"
    out = RESULTS_DIR / f"{date.today().isoformat()}-{name}.md"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(report, encoding="utf-8")
    print(f"Guardado en {out}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Concurrency test for the ratings API.")
    parser.add_argument("--url", required=True, help="Base URL of the api function, without trailing slash")
    parser.add_argument("--perfume", required=True, help="ID of an existing perfume to vote on")
    parser.add_argument("--n", type=int, default=50, help="Concurrent users (1-99, default 50)")
    parser.add_argument("--unsafe", action="store_true", help="Run the phase without transaction (needs ALLOW_UNSAFE_MODE=1)")
    parser.add_argument("--pause", type=int, default=120, help="Seconds between phases and before cleanup (default 120)")
    parser.add_argument("--cleanup", action="store_true", help="Delete the test votes and the test users at the end")
    parsed = parser.parse_args()
    if not 1 <= parsed.n <= 99:
        parser.error("--n tiene que estar entre 1 y 99")
    asyncio.run(main(parsed))

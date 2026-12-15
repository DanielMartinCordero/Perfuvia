"""Prueba de concurrencia de la API de valoraciones.

N usuarios de prueba (loadtest01..NN@perfuvia.test) votan el MISMO perfume a
la vez y luego se compara lo que dice Firestore con lo esperado:

  safe    cada usuario vota 1..5 en ciclo (con 50: count 50, suma 150)
  repeat  todos cambian su voto a 5 (count sigue en 50, suma 250)
  unsafe  (solo con --unsafe) como safe, pero con ?mode=unsafe: sin
          transacción, así que se espera que se pierdan votos

Antes de empezar se borran los votos de los usuarios de prueba en ese perfume
y se recalcula el agregado con los votos reales, para partir de datos limpios.
Con --cleanup se hace lo mismo al terminar.

Uso (ver README.md):
  python rate_concurrency.py --url https://.../api --perfume <id> [--n 50]
                             [--unsafe] [--cleanup]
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
REPO_ROOT = Path(__file__).resolve().parents[2]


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
    start.set()
    return await asyncio.gather(*tasks)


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


def reset(db, perfume_id, n):
    """Borra los votos de los usuarios de prueba y deja el agregado igual a
    la suma de los votos que quedan (los de usuarios reales)."""
    agg_ref = db.collection("ratings").document(perfume_id)
    for i in range(1, n + 1):
        agg_ref.collection("votes").document(test_uid(i)).delete()
    votes = [v.to_dict().get("stars", 0) for v in agg_ref.collection("votes").stream()]
    agg_ref.set({"count": len(votes), "sum": sum(votes), "updatedAt": firestore.SERVER_TIMESTAMP})
    return len(votes), sum(votes)


# ---------- Informe ----------


def summarize(name, results, base, expected_votes, state):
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
        "expected count/sum": f"{exp_count}/{exp_sum}",
        "stored count/sum": f"{state['count']}/{state['sum']}",
        "votes in Firestore": f"{state['real_count']}/{state['real_sum']}",
        "result": "OK" if good else "LOST UPDATES",
    }


def to_markdown(rows, args):
    cols = list(rows[0].keys())
    lines = [
        f"# Load test {date.today().isoformat()} ({'unsafe' if args.unsafe else 'safe'})",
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

        safe_votes = [i % 5 + 1 for i in range(n)]
        print("Fase safe...")
        results = await run_phase(client, url, args.perfume, tokens, lambda i: safe_votes[i], False)
        rows.append(summarize("safe", results, base, safe_votes, read_state(db, args.perfume)))

        print("Fase repeat...")
        repeat_votes = [5] * n
        results = await run_phase(client, url, args.perfume, tokens, lambda i: 5, False)
        rows.append(summarize("repeat", results, base, repeat_votes, read_state(db, args.perfume)))

        if args.unsafe:
            print("Fase unsafe...")
            base = reset(db, args.perfume, n)
            results = await run_phase(client, url, args.perfume, tokens, lambda i: safe_votes[i], True)
            rows.append(summarize("unsafe", results, base, safe_votes, read_state(db, args.perfume)))

    if args.cleanup:
        reset(db, args.perfume, n)
        print("Votos de prueba borrados y agregado recalculado.")

    report = to_markdown(rows, args)
    print()
    print(report)
    out = REPO_ROOT / "docs" / "load" / f"{date.today().isoformat()}-{'unsafe' if args.unsafe else 'safe'}.md"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(report, encoding="utf-8")
    print(f"Guardado en {out.relative_to(REPO_ROOT)}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Concurrency test for the ratings API.")
    parser.add_argument("--url", required=True, help="Base URL of the api function, without trailing slash")
    parser.add_argument("--perfume", required=True, help="ID of an existing perfume to vote on")
    parser.add_argument("--n", type=int, default=50, help="Concurrent users (1-99, default 50)")
    parser.add_argument("--unsafe", action="store_true", help="Add the phase without transaction (needs ALLOW_UNSAFE_MODE=1)")
    parser.add_argument("--cleanup", action="store_true", help="Delete the test votes at the end")
    parsed = parser.parse_args()
    if not 1 <= parsed.n <= 99:
        parser.error("--n tiene que estar entre 1 y 99")
    asyncio.run(main(parsed))

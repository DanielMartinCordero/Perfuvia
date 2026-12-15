# Ratings API concurrency test (experiment)

`rate_concurrency.py` makes N test users vote on the **same** perfume at the
same time and then checks Firestore. It shows the *lost update* problem:
without a transaction, two votes that read the aggregate at the same moment
overwrite each other and one of them is lost. With the transaction in
`functions/api.py`, Firestore retries the late one and no vote is lost.

## Phases

| Run | Phase | What each user does | Expected with `--n 50` |
|---|---|---|---|
| default | `safe` | votes 1..5 in a cycle | count 50, sum 150 |
| default | `repeat` | changes the vote to 5 | count 50, sum 250 |
| `--unsafe` | `unsafe` | like `safe`, with `?mode=unsafe` (no transaction) | count 50, sum 150, but usually less |

Counts and sums are added to the real votes already stored for that perfume.
Before each run the script deletes the test users' votes on that perfume and
recomputes the aggregate from the remaining votes. Use a perfume nobody is
voting on during the test.

The result table is printed and saved to `results/<date>-<safe|unsafe>.md`.

## Cost safeguards

The project cuts billing automatically when Cloud Monitoring sees too many
Firestore writes or reads per second. Before running, check those alert
policies. One phase makes about 100 writes (50 votes × 2 documents) and a
few hundred reads. The script waits `--pause` seconds (120 by default)
between phases and before cleanup, and deletes votes and users in small
batches, so no minute gets more than one phase.

## Setup

```powershell
cd experiments/load_test
python -m venv .venv
.venv\Scripts\pip install -r requirements.txt
$env:GOOGLE_APPLICATION_CREDENTIALS = "C:\path\to\service-account.json"   # never commit it
$env:FIREBASE_WEB_API_KEY = "<web apiKey from lib/firebase_options.dart>"
```

The test users are `loadtest01..NN@perfuvia.test`. They are created when the
script starts (no password) and sign in with a custom token.

The script has no App Check token, so during the test the function needs
`API_REQUIRE_APP_CHECK=0` in `functions/.env` (and `ALLOW_UNSAFE_MODE=1` for
`--unsafe`). Deploy only the `api` function, run the test, then remove those
lines and deploy `api` again.

## Run

```powershell
.venv\Scripts\python rate_concurrency.py --url https://europe-southwest1-parfumdex.cloudfunctions.net/api --perfume <perfumeId>
.venv\Scripts\python rate_concurrency.py --url https://europe-southwest1-parfumdex.cloudfunctions.net/api --perfume <perfumeId> --unsafe --cleanup
```

| Argument | Meaning |
|---|---|
| `--url` | Base URL of the `api` function (no trailing slash) |
| `--perfume` | ID of an existing perfume |
| `--n` | Concurrent users, 1-99 (default 50) |
| `--unsafe` | Run the phase without transaction instead of the safe ones |
| `--pause` | Seconds between phases and before cleanup (default 120) |
| `--cleanup` | At the end, delete the test votes (and the aggregate if no real votes are left) and the test users |

Failed requests (429, 5xx, network) are retried up to 5 times with
exponential backoff.

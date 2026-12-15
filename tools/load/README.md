# Ratings API load test

`rate_concurrency.py` makes N test users vote on the **same** perfume at the
same time and then checks Firestore: with the transaction no vote is lost;
with `?mode=unsafe` (no transaction) some are.

## Phases

| Phase | What each user does | Expected with `--n 50` |
|---|---|---|
| `safe` | votes 1..5 in a cycle | count 50, sum 150 |
| `repeat` | changes the vote to 5 | count 50, sum 250 |
| `unsafe` (only with `--unsafe`) | like `safe`, without transaction | count 50, sum 150, but usually less |

Counts and sums are added to the real votes already stored for that perfume.
Before the first phase (and before `unsafe`) the script deletes the test
users' votes on that perfume and recomputes the aggregate from the remaining
votes, so every phase starts from consistent data. `--cleanup` does the same
at the end. Use a perfume nobody is voting on during the test.

The result table is printed and saved to `docs/load/<date>-<safe|unsafe>.md`.

## Setup

```powershell
cd tools/load
python -m venv .venv
.venv\Scripts\pip install -r requirements.txt
$env:GOOGLE_APPLICATION_CREDENTIALS = "C:\path\to\service-account.json"   # never commit it
$env:FIREBASE_WEB_API_KEY = "<web apiKey from lib/firebase_options.dart>"
```

The test users are `loadtest01..NN@perfuvia.test`. They are created on the
first run (no password) and sign in with a custom token.

The script has no App Check token, so during the test the function needs
`API_REQUIRE_APP_CHECK=0` in `functions/.env` (and `ALLOW_UNSAFE_MODE=1` for
`--unsafe`). Deploy, run the test, then remove those lines and deploy again.

## Run

```powershell
.venv\Scripts\python rate_concurrency.py --url https://europe-southwest1-parfumdex.cloudfunctions.net/api --perfume <perfumeId> --n 50 --cleanup
.venv\Scripts\python rate_concurrency.py --url https://europe-southwest1-parfumdex.cloudfunctions.net/api --perfume <perfumeId> --unsafe --cleanup
```

| Argument | Meaning |
|---|---|
| `--url` | Base URL of the `api` function (no trailing slash) |
| `--perfume` | ID of an existing perfume |
| `--n` | Concurrent users, 1-99 (default 50) |
| `--unsafe` | Add the phase without transaction |
| `--cleanup` | Delete the test votes at the end |

Failed requests (429, 5xx, network) are retried up to 5 times with
exponential backoff.

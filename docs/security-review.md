# Security review: what if the client lies?

Scope: `functions/api.py`, `functions/ratings.py`, `functions/donations.py`,
`functions/price_alerts.py` (plus `functions/rate_limit.py`),
`lib/firestore.rules` and `server/` (`bin/server.dart`, `lib/protocol.dart`,
`lib/rooms.dart`).

Assumption: the client can send any body, header, path, order or number of
requests. Only checks done in the Cloud Functions, the Firestore rules or the
WebSocket server count.

Method: the checklist in `.claude/agents/lying-client-reviewer.md`, applied
by reading the code. Nothing was changed.

## Findings

| Case | Where it is defended (file:line) | Result | Proposal |
|---|---|---|---|
| Donation amount changed (0.01, 1 000 000, negative, `5.5`, `"5"`, `true`) | `donations.py:51-59` only accepts the ints 2, 5 or 10 (bool excluded); `api.py:224-226` returns 400 otherwise | protected | — |
| Amount or user changed between Checkout and webhook | `donations.py:84` (`paid_decision` compares the stored order's uid and amount with Stripe's `client_reference_id` and `amount_total`); the order is written by the server only (`donations.py:121-127`, rules `firestore.rules:118-123`) | protected | — |
| Fake "payment completed" (open the success URL by hand, forge a webhook) | Badge only from the signed webhook: `donations.py:147-155` (`construct_event` with the webhook secret) | protected | — |
| Votes out of range (0, 6, 7, -1, 10**100) | `ratings.py:42-43`; `api.py:187-189` → 400 | protected | — |
| Weird vote types (`4.0`, `"4"`, `true`, `null`, list, broken JSON, empty body) | `ratings.py:37-41` (dict required, int only, bool excluded); `get_json(silent=True)` at `api.py:187` turns broken JSON into `None` → 400 | protected | — |
| Odd perfume IDs in the path (`.`, `..`, `a/b`, > 100 chars) | `ratings.py:28` (no `/`), `ratings.py:59` → 400 at `api.py:153-154` | protected | — |
| Firestore-reserved IDs (`__foo__`) in `/perfumes/{id}/rating` | Not filtered: `parse_rating_path` accepts them and Firestore raises `InvalidArgument`, caught by `api.py:122-125` as a 500 | risk (low) | Also reject `^__.*__$` in `ratings.py:59`, so it is a 400 and not a 500 in the logs |
| `supporter` / `supportedAt` set by the client | Create forbids them (`firestore.rules:133-134`); update requires them unchanged (`firestore.rules:144-145`); only the webhook writes them (`donations.py:191-192`, Admin SDK) | protected | — |
| Delete and recreate the profile to change the badge | Recreate goes through `firestore.rules:131-135` again, so the badge can only be lost, never gained | protected | — |
| `lastNotifiedPrice` set or changed by the client | Not allowed on create (`firestore.rules:222-226`); must stay the same on update (`firestore.rules:237-238`) | protected | — |
| Delete and recreate a wishlist item to reset `lastNotifiedPrice` | Allowed (`firestore.rules:240`, then create). The only effect is that the user can be notified again about their own wish on the next real drop | protected (by design) | — |
| Fake price alerts (`alerts`) or fake price drops | `alerts` create/delete denied, only `read` can change (`firestore.rules:265-271`); `perfumes` is read-only (`firestore.rules:36`), so a client cannot trigger `onPerfumePriceDrop` (`price_alerts.py:134-155`) | protected | — |
| Writing `ratings` / `votes` directly | `firestore.rules:62` and `firestore.rules:67` deny all writes; only `api` writes them | protected | — |
| Writing another user's profile, vault, wishlist, devices or alerts | Every subcollection uses `isUser(userId)` (`firestore.rules:14`, `:126-150`, `:175-193`, `:216-240`, `:256-257`, `:266-268`) | protected | — |
| Voting or removing a vote as another user | The vote document id is the uid from the verified token (`api.py:253`, `:269`, `:198`, `:214`); no uid is read from the body | protected | — |
| Reading another user's orders or votes | `firestore.rules:119-121` (orders: own uid only, list limited to 20); `firestore.rules:66` (votes: owner only) | protected | — |
| Taking another user's handle, or a second handle | `firestore.rules:75-87` (uid must be the caller's, profile username must match, delete only with the profile) | protected | — |
| Registering someone else's FCM token in my own `devices` | `firestore.rules:248-257` checks the format only. Whoever knows another phone's token could make it receive their own price alerts | risk (low) | Accept, since FCM tokens are hard to obtain. Optionally store the uid in the device document and check it in `_send_push` |
| Voting twice | One vote per uid (`api.py:198`); a second vote replaces the first (`ratings.py:78-80`) | protected | — |
| Two votes, or a vote and an unvote, at the same time | Firestore transactions with 20 attempts (`api.py:292-330`); 503 + `Retry-After` when they run out (`api.py:300-302`) | protected | — |
| `?mode=unsafe` (no transaction) | Only works if the server sets `ALLOW_UNSAFE_MODE=1` (`api.py:48`, `:191-193`) → 403 otherwise | protected (check deployed env) | Make sure `ALLOW_UNSAFE_MODE` is never in the `.env` used for production deploys |
| Vote / donation flooding | In-memory limits: 5 votes and 3 donations per user and minute (`api.py:52-55`, `:270-273`, `rate_limit.py:24-48`). Each instance keeps its own count, so with `max_instances=2` (`api.py:100`) a user gets up to 2× that | protected (low residual risk) | Accept; it is a small, fixed cap |
| Same Stripe webhook twice, or two at once | `donations.py:82-83` (`already_paid`) inside a transaction (`donations.py:176-193`); `_mark_expired` only touches pending orders (`donations.py:199`) | protected | — |
| Many donation attempts creating pending orders | 3 per minute per user (`api.py:222-223`); pending orders are harmless and expire through the webhook | protected | — |
| Skipping App Check (no header, fake token) on POST/DELETE | `api.py:260-267` → 401; anonymous accounts are rejected before that (`api.py:257-258`) | protected (check deployed env) | `API_REQUIRE_APP_CHECK=0` (`api.py:45`) turns it off for load tests: make sure that value is never in the `.env` deployed to production |
| Unauthenticated `GET /perfumes/{id}/rating` and `GET /health` | No token or App Check by design (public data). Each call costs 1 Firestore read (`api.py:174`, `:181`); the only cap is `max_instances=2` × `concurrency=40` (`api.py:100-101`) | risk (low) | Add `Cache-Control: public, max-age=60` to GET responses in `_response` (`api.py:364`), or a per-IP limit |
| Revoked session token | `auth.verify_id_token` without `check_revoked` (`api.py:253`): a revoked token works until it expires (≤ 1 h) | risk (low) | `verify_id_token(token, check_revoked=True)` for writes (costs one Auth lookup) |
| Invented perfumeId when voting | `api.py:277-286` reads `perfumes/{id}` → 404 | protected | — |
| Invented perfumeId when removing a vote | Not checked (`api.py:210-218`), but there is no vote so nothing is written (`api.py:323-325`) | protected | — |
| Invented perfumeId in wishlist / vault | Rules only check type and length (`firestore.rules:158`, `:203-204`). It only affects the user's own data and never triggers an alert | protected (by design) | — |
| Invented perfumeId over WebSocket | `protocol.dart:20-23` (id format); rooms are created on demand and removed when empty (`rooms.dart:26`, `:56-57`) | protected | — |
| Huge, broken or unknown WS messages | `protocol.dart:36` (max 512 chars, strings only), `:38-44` (JSON object), `:46-56` (only join/leave/ping); `server.dart:70` ignores the rest | protected | — |
| Spamming join/leave between rooms | No per-connection message rate (`server.dart:67-83`). Each join or leave broadcasts `viewers` to both rooms (`server.dart:74-79`, `:98-108`): one client can flood every viewer of a popular perfume | risk (medium) | Per-connection limit (for example 5 join/leave per 10 s, then close with 1008) in `_onConnection` |
| Many connections from one client | Only a global cap of 500 (`server.dart:26`, `:60-64`). One script can fill it and lock everyone out, and inflate the "N people watching" counter of any perfume | risk (medium) | Per-IP connection cap (for example 5) using `X-Forwarded-For` on Cloud Run, and/or require a Firebase ID token in `/ws` |
| Publishing fake WS events | `server.dart:113-120` (secret required, closed when none is set), `:122-141` (size and shape) | protected | Optional: constant-time compare at `server.dart:118` |

## Risks, most serious first

1. **WebSocket: no per-IP connection cap** (`server.dart:26`, `:60-64`).
   One script can open the 500 connections, lock out every real user and
   inflate the live viewer count.
2. **WebSocket: no message rate limit** (`server.dart:67-83`). Toggling
   join/leave makes the server broadcast to whole rooms.
3. **Unauthenticated GET routes cost Firestore reads** (`api.py:174`,
   `:181`). This is bounded by `max_instances`, but nothing is cached.
4. **Reserved Firestore IDs give a 500** instead of a 400 (`ratings.py:59`).
5. **Revoked tokens stay valid until they expire** (`api.py:253`).
6. **Someone else's FCM token can be registered** (`firestore.rules:248-257`).
   Exploiting it requires that token.

## Not verifiable from the code

- The values of `API_REQUIRE_APP_CHECK` and `ALLOW_UNSAFE_MODE` in the
  deployed `api` function: they come from `functions/.env` at deploy time.
  Check them in the Cloud Run console for `api`, or before each deploy.
- Whether App Check is enforced for Firestore itself (Firebase console →
  App Check → Firestore). The rules do not check it.
- Cloud Run settings of the WebSocket server (`max-instances=1`, ingress,
  `PUBLISH_SECRET` set).

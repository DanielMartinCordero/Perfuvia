# Perfuvia live server (WebSocket)

A small Dart server (shelf + shelf_web_socket) that pushes live updates to
the app while a perfume detail is open:

- **Viewers**: how many people are looking at the same perfume right now.
  Open the same perfume in two browsers or phones and the number goes up.
- **Price drops**: when the `onPerfumePriceDrop` Cloud Function detects a
  lower price, it calls `POST /publish` and everyone viewing that perfume
  gets it instantly.

There is one room per perfume (`lib/rooms.dart`) and each connection is in at
most one room.

## Endpoints

| Route | What it does |
|---|---|
| `GET /health` | `{status, connections, rooms}` |
| `GET /ws` | WebSocket. Protocol in `lib/protocol.dart` |
| `POST /publish` | Body `{perfumeId, event: {type, ...}}`, header `X-Publish-Secret`. Forwards the event to that perfume's room. Disabled (503) if `PUBLISH_SECRET` is not set. |

Messages (JSON):

- client → server: `{"type":"join","perfumeId":"X"}`, `{"type":"leave"}`, `{"type":"ping"}`
- server → client: `{"type":"viewers","perfumeId":"X","count":N}`,
  `{"type":"price_drop","perfumeId":"X","price":49.95,"storeName":"Druni"}`, `{"type":"pong"}`

Unknown types, invalid perfume IDs and messages over 512 characters are
ignored. At most 500 connections at once.

## Security

Listeners on `/ws` are not authenticated: they only receive public data
(prices and viewer counts), the same data anyone can read from the catalog.
Only publishing needs the shared secret, so nobody can send fake price drops.

## Run locally

```powershell
cd server
dart pub get
$env:PUBLISH_SECRET = "local-secret"
dart run bin/server.dart          # listens on http://localhost:8080
```

```powershell
dart test
```

## Deploy (Cloud Run)

```powershell
gcloud run deploy perfuvia-ws --source server --region europe-southwest1 --allow-unauthenticated --max-instances 1 --min-instances 0 --timeout 3600 --set-env-vars PUBLISH_SECRET=<secret>
```

- `--max-instances 1`: rooms live in this process's memory. With two
  instances, two people on the same perfume could land on different
  instances and not see each other. Scaling out would need a shared bus
  (Pub/Sub or Redis) so every instance gets every event.
- `--min-instances 0`: no cost while nobody is connected (the first
  connection after a while takes a moment to start).
- `--timeout 3600`: Cloud Run closes WebSockets after the request timeout
  (max 60 min). The app reconnects on its own.

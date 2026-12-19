# Perfuvia

A mobile and web app for fragrance collectors: browse a perfume catalog, keep a personal vault of the bottles you own and (planned) work out how much liquid is left in an opaque bottle from its weight.

Built with **Flutter** and **Firebase** (Authentication, Cloud Firestore, Cloud Functions, App Check and Hosting). Runs on **Android** and **Web**. iOS is not configured.

**Live demo:** [perfuvia.com](https://perfuvia.com)

## Current features

- Onboarding (3 swipeable pages, shown only on first launch) and a splash screen.
- Email/password sign-up and sign-in, with specific messages for the common errors (email already in use, weak password, invalid credentials).
- Google sign-in: Authentication with Google in Android and Web
- Catalog of perfumes as a grid, in alphabetical order and in pages of 48 with a **Cargar más** (load more) button, genre and season filters, plus in-memory search by name, brand or note.
- Perfume detail: olfactory pyramid, seasons and retail offers. The URL carries the perfume id, so it survives a page reload on web.
- Personal vault: add perfumes from the detail screen; the list updates in real time. Free tier limited to 5 perfumes. A **Últimos 30 días** (last 30 days) chip shows only the bottles added in the last 30 days.
- Bottle photos: take or pick a photo of each bottle in the vault. It is compressed on the device and shown on the back of the card instead of the catalog image.
- Nearby perfume shops (at the end of every perfume detail): on tap, asks for location permission, finds the 5 closest of ~1,100 shops in Spain (OpenStreetMap data), shows them on a map and in a list sorted by distance, and opens a card with address, opening hours, phone and directions. If the device cannot give its position, it offers the area of the last search.
- Profile: view and edit your display name, see and delete the saved search area, sign out.
- Route guard: private screens redirect to login when there is no session.

Planned: remaining-volume calculator from scale tare data, retail price comparison, an AI-assisted advisor.

## Architecture overview

The backend uses four communication models, plus Stripe calling back into it:

```mermaid
flowchart LR
  subgraph Client["Flutter app (Android / Web)"]
    APP[App]
  end

  subgraph Firebase["Firebase / Google Cloud"]
    API["api<br/>HTTP function"]
    NEAR["nearbyStores<br/>callable function"]
    WH["stripeWebhook<br/>HTTP function"]
    FS[(Cloud Firestore)]
    TRIG["onPerfumePriceDrop<br/>Firestore trigger"]
    SCHED["Cloud Scheduler<br/>06:00 Madrid"]
    BOD["brandOfDay<br/>scheduled function"]
    FCM["Firebase Cloud Messaging"]
    WS["perfuvia-live<br/>WebSocket server (Cloud Run)"]
  end

  WIKI["Wikipedia REST API"]
  STRIPE["Stripe Checkout"]

  %% 1. Request/response (HTTP)
  APP -- "HTTP: ratings, donations" --> API
  APP -- "callable: nearby shops" --> NEAR
  APP -- "HTTP: brand summary" --> WIKI
  API --> FS
  NEAR --> FS

  %% 2. Event-driven
  FS -- "perfumes/{id} updated" --> TRIG
  TRIG -- "push" --> FCM
  FCM -. "notification (Android)" .-> APP

  %% 3. Scheduled
  SCHED -- "cron" --> BOD
  BOD -- "highlights/today" --> FS

  %% 4. Realtime
  APP <== "WebSocket: join / viewers / price_drop" ==> WS
  TRIG -- "POST /publish" --> WS

  %% Payments
  APP -- "opens Checkout URL" --> STRIPE
  STRIPE -- "signed webhook" --> WH
  WH -- "order paid, supporter badge" --> FS
```

When each model fits:

- **Request/response (HTTP):** the client needs an answer now and waits for it, like a vote, a donation, a shop search or a Wikipedia summary.
- **Event-driven (trigger):** something must happen *because data changed*, whoever changed it, and nobody waits for it, like a price drop sending pushes.
- **Scheduled (cron):** work that depends on time, not on users, like choosing the brand of the day at 06:00.
- **Realtime (WebSocket):** the server must push to clients that are already connected, in under a second, like viewer counts and live price drops on an open perfume.

| Function / service | Region | Trigger | What it does |
|---|---|---|---|
| `api` | `europe-southwest1` (Madrid) | HTTPS request | Ratings (`GET`/`POST`/`DELETE /perfumes/{id}/rating`), `POST /donations` (creates the Stripe Checkout session) and `GET /health` |
| `nearbyStores` | `europe-southwest1` | Callable (HTTPS, App Check enforced) | The 5 closest perfume shops to a position (geohash cells) |
| `stripeWebhook` | `europe-southwest1` | HTTPS request from Stripe | Checks the signature and marks the order as paid and the user as supporter, in a transaction |
| `onPerfumePriceDrop` | `europe-west1` (Belgium) | Firestore: `perfumes/{id}` updated | Detects a lower best price, saves alerts, sends FCM pushes and calls `/publish` on the WebSocket server |
| `brandOfDay` | `europe-west1` | Cloud Scheduler, `0 6 * * *` Europe/Madrid | Picks the brand of the day and writes `highlights/today` |
| `stopBilling` | `europe-southwest1` | Pub/Sub topic `budget-alerts` | Detaches billing when the budget is exceeded (see [Cost safeguards](#cost-safeguards)) |
| `perfuvia-live` | `europe-southwest1` (Cloud Run) | WebSocket + HTTP | Live viewer counts and price drops per perfume (see [`server/README.md`](server/README.md)) |
| Cloud Firestore | `eur3` (Europe multi-region) | — | Catalog, profiles, vaults, wishlists, ratings, orders |
| Wikipedia | — | HTTP from the client | Summary of the brand of the day (`lib/services/wikipedia_service.dart`) |

## Serverless (FaaS) vs alternatives

| | Cloud Functions for Firebase (2nd gen) | AWS Lambda | Supabase Edge Functions |
|---|---|---|---|
| Pricing | Pay per invocation, CPU and memory time; the Blaze plan includes a monthly free tier (2M invocations) | Pay per request and GB-second; free tier of 1M requests per month | Included invocations per plan (500k on the free plan), then pay per invocation |
| Cold starts | Seconds for Python, because each function is a Cloud Run container. `min_instances=0` keeps it at zero cost when idle | Usually shorter for Python; provisioned concurrency removes them, but costs extra | Very short (Deno isolates, not containers) |
| Firestore integration | Native: Firestore, Auth, Pub/Sub and Scheduler triggers, and the Admin SDK with no credentials to manage | No Firestore; it would need DynamoDB or calls to Google APIs with a service-account key | No Firestore; built around Postgres (database webhooks) |
| Languages | Node.js and Python with the Firebase CLI | Many runtimes, plus custom ones | TypeScript / JavaScript (Deno) |

**Why Firebase.** The app already used Firestore, Auth, App Check and Hosting. A Firestore trigger (`onPerfumePriceDrop`) and a scheduled function (`brandOfDay`) are a decorator away, with no extra service or IAM wiring. One CLI deploys rules, functions and hosting. Usage this small fits inside the Blaze free tier, and the [cost safeguards](#cost-safeguards) cap the rest.

**Limits we hit.**

- **Regions.** Madrid (`europe-southwest1`) has no Cloud Scheduler, so `brandOfDay` runs in `europe-west1`. Firestore triggers run in `europe-west1` too, the region Firebase recommends for the `eur3` database. The HTTP functions stay in Madrid, closest to the users.
- **Scaling is capped on purpose.** `max_instances` is 3 for `nearbyStores`, 2 for `api` (40 requests at once each), 2 for `stripeWebhook` and `onPerfumePriceDrop`, and 1 for `brandOfDay` and `stopBilling`. Traffic above that waits or gets a 429 instead of multiplying the bill.
- **State in memory is per instance.** Rate limits and the known-perfume cache live in each instance, so they are approximate.
- **Cold starts** of a few seconds on the first call after idle time.

## Architecture

```
lib/
  main.dart            Firebase + preferences init, MaterialApp.router
  routes/              app_routes.dart: route table, constants, redirect guard
  models/              Perfume, CatalogEntry, RetailOffer, TareInfo,
                       UserProfile, VaultItem
  services/            auth_service, users_service, perfumes_service,
                       catalog_search_service, vault_service,
                       preferences_service
    app_check_services/ App Check providers, debug token on web
    map_services/      location_service (geolocator), nearby_stores_service
                       (session cache), cloud_function_stores_repository,
                       distance_ranking/ (isolate on native, main thread on web)
    photo_services/    photo_service (picker, camera permission, lost photos),
                       image_compression/ (isolate on native, picker on web)
  screens/             splash, onboarding, login, register, home_shell,
                       explore (catalog), perfume_detail, vault, profile
  widgets/             perfume_card, vault_item_card, search_bar_widget,
                       catalog_filters (genre and season chips, side panel)
    nearby_stores/     section (state machine), blurred placeholder,
                       flutter_map map, sorted list, shop details sheet
    vault_card/        flip card (front, back), edit sheet,
                       vault_photo_section/ (photo section, source dialog)
  config/              map_config.dart: tile server, user agent, attribution
  utils/               validators.dart, search_normalizer.dart,
                       distance_format.dart
                       (pure functions, no Flutter or Firebase)
functions/             Cloud Functions (Python): nearbyStores, api, stripeWebhook,
                       onPerfumePriceDrop, brandOfDay, stopBilling, and their tests
server/                WebSocket server (Dart, Cloud Run)
bruno/perfuvia-api/    Bruno collection for the api function
experiments/           Load test and price-drop scripts
tools/seeder/          Node script that bulk-loads the catalog into Firestore
tools/stores/          Node scripts that geocode and load the shops
```

**Why it is split this way.** Each layer has one job, so a change in one place does not ripple through the rest:

- `models/` are plain, immutable Dart classes with `fromFirestore` / `toFirestore`. They know nothing about widgets.
- `services/` are the only layer that talks to Firebase. Screens ask a service for objects and never build Firestore queries themselves. The two intentional exceptions are the session check in the splash and in the router guard.
- `screens/` compose widgets and decide what to show for each state (loading, empty, error, data).
- `widgets/` are reusable pieces that receive data and callbacks; they do not navigate or fetch.
- `routes/` holds every path as a constant and the navigation rules in one place.
- `utils/` holds pure functions such as form validators, which are easy to test.

### Key decisions

- **Typed Firestore access.** Every service creates its collection reference once with `withConverter`, using the model's `fromFirestore` / `toFirestore` (`Perfume`, `UserProfile`, `VaultItem`). The app works with objects, not raw maps.
- **go_router.** It declares the whole route table in one place, supports URLs with parameters on web (`/explore/detail/:id`), and expresses the auth guard as a single `redirect` function. It is maintained by the Flutter team. The three tabs use `StatefulShellRoute`, which keeps each tab alive when switching.
- **`go` instead of `push` for the detail.** On web, `push` does not update the browser URL, so reloading would lose the screen. The detail is a nested route under the catalog, so the back button still returns to it.
- **Search over a single index document.** Firestore cannot search text inside a field, so the first time the user types in the search bar, the catalog screen downloads `catalog/searchIndex` (1 read per session), a summary of every perfume (`CatalogEntry`), and searches it in memory. Without a search, the screen shows the paginated list instead (see [Firestore queries](#firestore-queries)), so a user who never searches never downloads the index. `CatalogSearchService` is a singleton, so the index stays loaded across screens. Results are ranked: name starts with the query, then word prefixes, then substrings, then notes. The full perfume is read only when its detail opens.
- **Catalog reads once; the vault listens.** Each screen's choice is explained in [Firestore queries](#firestore-queries).
- **Wide-screen catalog (provisional).** From 900 px wide, the catalog shows the genre and season filters in a left panel (on phones they are two rows of chips under the search bar), and cards up to 220×320 px in at most 6 columns, centered with empty strips at the sides. Fewer cards on screen also keeps web scrolling smooth (see Known limitations). This logic lives in `explore_screen.dart` for now; the planned redesign will move layout decisions to one shared place.
- **Errors are not swallowed in the vault checks.** If the duplicate or limit check cannot run (offline, permissions), nothing is added and the user sees an error.
- **Nearby shops go through a Cloud Function.** Firestore cannot query by radius, so each shop stores its `geohash` (nearby points share a prefix) plus its 3-, 4- and 5-character prefixes, which are the map "cells" it falls in. The function `nearbyStores` (Python) works out which cells cover the search circle, fetches the shops in those cells with a single `in` query, and drops the ones outside the circle. It tries 2, 10, 25 and 40 km and stops at the first radius with 5 shops, so a search in a city centre reads only the shops within 2 km. Clients cannot read `stores` at all, so nobody can download the whole collection.
- **Location is asked for only on tap,** never when a detail opens. The result is cached in memory for 30 minutes and shared by every perfume detail; the refresh button searches again. The device position is never stored: only a rounded area (2 decimals, about 1 km) is saved in the user's own profile, so the next search can fall back to it, and the profile has a button to delete it.
- **OpenStreetMap tiles** are requested with the app's package name as user agent (`userAgentPackageName`), as their tile usage policy requires, and the attribution is always visible under the map. The public tile server is meant for light use; before a public release the tiles will move to a commercial provider (MapTiler).

## Dart functions as values

Where each use of functions as values is in the app:

| Concept | File | Symbol |
|---|---|---|
| Own function `typedef` | `lib/widgets/catalog/brand_of_day_card.dart` | `typedef PerfumeTapCallback = void Function(Perfume perfume)` |
| Callback from parent to child | `lib/screens/explore_screen.dart` → `lib/widgets/catalog/brand_of_day_card.dart` | `ExploreScreen` passes `onPerfumeTap: (Perfume perfume) => context.go(...)` to `BrandOfDayCard`, which passes it on to `_BrandPerfumeRow` as `onTap`. The card does not know how to navigate; the screen decides |
| `map` | `lib/models/perfume.dart`, `lib/services/highlights_service.dart` | `Perfume.fromFirestore` turns the raw offers into `RetailOffer`s; `getPerfumesOfBrand` turns each Firestore document into a `Perfume` |
| `where` | `lib/models/perfume.dart`, `lib/services/live_service.dart` | `bestOffer` keeps only offers in stock; `watchPerfume` keeps only the events of one perfume |
| `fold` | `lib/utils/perfume_lists.dart` | `lowestPrice`: cheapest in-stock price of the brand row ("desde X €") |
| `sort` with a function | `lib/utils/perfume_lists.dart` | `prepareBrandRow`: `withImage.sort(compareBy((p) => p.name.toLowerCase()))` |
| Closure that captures state | `lib/utils/perfume_lists.dart` | `compareBy(key)` returns a comparator that remembers `key` after `compareBy` has returned |

Tests: `test/perfume_lists_test.dart`.
## Data model

| Path | Contents | Access (see `lib/firestore.rules`) |
|---|---|---|
| `perfumes/{id}` | Catalog entry | Read: anyone. Write: nobody from the client. |
| `catalog/searchIndex` | Search index: `items` with id, brand, name, image, genre and notes of every perfume | Read: anyone. Write: nobody from the client (the seeder uses the Admin SDK). |
| `stores/{osmId}` | Perfume shop: `chain`, `address`, `postalCode`, `city`, `location` (GeoPoint), `geohash` and its prefixes `geohash3`/`geohash4`/`geohash5`, `phone`, `weeklyHours` (map `mon`..`sun` of `"HH:MM-HH:MM"` slots), `osmIds`, `updatedAt` (Timestamp) | Nobody from the client. Read by the `nearbyStores` function; written by `tools/stores/seed_stores.mjs`. |
| `users/{uid}` | Profile (email, display name, created at, ...). Optional `lastSearchLocation` (GeoPoint, rounded to ~1 km), `lastSearchAt` (Timestamp) and `lastSearchArea` (city of the closest shop) | Owner only. |
| `users/{uid}/vault/{itemId}` | One owned bottle. Optional `userBottlePhoto`: the user's photo as Base64 JPEG text, under 300,000 characters | Owner only. |
| `orders/{sessionId}` | Donation order: `uid`, `amount` (EUR), `currency`, `status` (`pending`, `paid`, `expired`), `createdAt`, `paidAt` | Owner reads (list only filtered by their uid). Written only by the `api` function and the Stripe webhook. |
| `users/{uid}/devices/{token}` | One Android device for push notifications: `token` (same as the document ID), `platform`, `updatedAt` | Owner only (no list). Read by the `onPerfumePriceDrop` function, which deletes tokens FCM reports as invalid. |
| `users/{uid}/alerts/{id}` | Price drop history: `perfumeId`, `name`, `imageUrl`, `oldPrice`, `newPrice`, `storeName`, `createdAt`, `read` | Owner reads and can only change `read`. Written only by `onPerfumePriceDrop`. |
| `highlights/today` | Brand of the day: `brand`, `date` (`YYYY-MM-DD`, Madrid time), `perfumeCount`, `recent` (last 7 brands), `updatedAt`. Written every day at 06:00 by the scheduled `brandOfDay` function | Read: anyone. Write: only the function. |
| `ratings/{perfumeId}` | Rating aggregate: `count`, `sum`, `updatedAt` | Read: anyone. Write: only the `api` function, inside a transaction. |
| `ratings/{perfumeId}/votes/{uid}` | One user's vote: `stars` (1-5), `updatedAt` | Read: the voter only. Write: only the `api` function. |

Minimal `perfumes` document (exact field names are in `lib/models/perfume.dart`; `prices` and `tareInfo` are optional):

```
name: "Dior Sauvage Eau de Toilette"   brand: "Dior"      concentration: "EDT"
nominalMl: 100                         imageUrl: "https://..."
season: ["spring", "summer"]
notes: { top: [...], heart: [...], base: [...] }
```

The catalog shipped with the maintainer's Firebase project is **sample data**: external image URLs and illustrative prices.

## Firestore queries

The content collection is `perfumes` (993 documents in the demo catalog). Every query lives in a service; screens never build them.

| Query | Where it is used | Code |
|---|---|---|
| **`orderBy` + `limit`** | Vault tab: the 5 most recent bottles, newest first | `VaultService.streamUserVault()`: `orderBy('addedAt', descending: true).limit(freeLimit)` |
| **Range on a date** | Vault tab, **Últimos 30 días** chip: only the bottles added in the last 30 days | `VaultService.streamUserVault(onlyRecent: true)` adds `where('addedAt', isGreaterThanOrEqualTo: <now − 30 days>)` |
| **Pagination with `startAfterDocument`** | Catalog tab with an empty search bar: the whole catalog in alphabetical order, 48 at a time, with a **Cargar más** button | `PerfumesService.getPerfumesPage()`: `orderBy('name').limit(48)`, then `.startAfterDocument(lastDoc)` for each next page |
| **`where` with two conditions** | Catalog tab, genre and season chips: for example, women's perfumes for summer. It paginates like the full list | `PerfumesService.getPerfumesPage(genre: ..., season: ...)`: `where('genre', isEqualTo: ...).where('season', arrayContains: ...).orderBy('name').limit(48)` |

Notes on each one:

- **Pagination.** The service returns the page and its last document; the screen keeps that document as the cursor and passes it back for the next page. A page with fewer than 48 perfumes means there are no more, and the button is replaced by an end-of-catalog message. 48 fills complete rows with 2, 3, 4 or 6 columns and stays under the 50 per query that the security rules allow (`smallList(50)`). The search bar still searches the index document, because Firestore cannot search text inside a field.
- **Date range.** The range and the `orderBy` are on the same field (`addedAt`), so the single-field index that Firestore creates automatically is enough: no composite index is needed. While the chip is on, the vault only sees part of the bottles, so it does not show the "limit reached" state; the detail screen still checks the limit with `count()` before adding.
- **Filters.** `genre` and `season` only take a few fixed values (`male`/`female`/`unisex` and `spring`/`summer`/`fall`/`winter`, checked by the seeder), so they are chips instead of drop-down lists. `season` is a list, so its condition is `arrayContains`. Tapping the selected chip clears that filter. Changing a filter is a different query: the screen drops the loaded pages and starts again from the first one, and a page that was still loading for the old filters is discarded. The filters apply to the paginated list, not to the search, because the search index does not store seasons.
- **Composite indexes.** Filtering on one field and ordering by another needs a composite index: the matching documents must be together in the index and already sorted by name. The user can pick genre, season or both, so there are three indexes, declared in [`firestore.indexes.json`](firestore.indexes.json) (referenced from `firebase.json`) and deployed with `firebase deploy --only firestore:indexes`, never created from the console:

  | Filters | Index |
  |---|---|
  | Genre | `genre ASC, name ASC` |
  | Season | `season CONTAINS, name ASC` |
  | Both | `genre ASC, season CONTAINS, name ASC` |

  The vault queries and the unfiltered catalog need no composite index: they filter and order on the same field, or only order.

### Listening (`snapshots`) or reading once (`get`)

| Screen | Choice | Why |
|---|---|---|
| Vault | **Listens** (`snapshots()`) | The vault changes from another screen (the perfume detail adds bottles) and from its own edit sheet, and the list must show it at once. It is cheap to listen to: at most 5 small documents of one user. The subscription is cancelled in `dispose()`. |
| Vault with **Últimos 30 días** | **Listens** | Same screen and same reasons. Turning the chip on or off cancels the current subscription and opens one for the new query, so there is never more than one listener. |
| Catalog list (paginated) | **Reads once** (`get()`) | The catalog is read-only for users and only changes when the seeder runs. Listening would keep a connection open for data that does not change, and every page would need its own listener, which does not fit cursor pagination. |
| Catalog search | **Reads once** | `catalog/searchIndex` is one document, read the first time the user types and kept in memory for the whole session. |
| Perfume detail | **Reads once** | The perfume is read by id when the detail opens. Its data does not change while the user is looking at it. |
| Profile | **Reads once** | Only the user edits the profile, from this same screen, so after a save the screen already has the new data. |

## Document vs relational database

**Why Firestore fits.** Most of what the app reads is one self-contained thing at a time. A perfume carries its notes pyramid, seasons and offers inside one document, a profile is one document, and a vault or wishlist is a small subcollection under its owner. Most screens are a single document read by id or a short page, and the price is per document read. Listeners (`snapshots()`) give the vault and the supporter badge real-time updates for free. The security rules decide access per document (`isUser(userId)`), so the app talks to the database directly with no API layer for most features.

**Where the lack of SQL shows**, with the workaround used in this repo and what PostgreSQL would do:

| Need | Firestore in this repo | PostgreSQL |
|---|---|---|
| **Aggregates** (average rating) | No server-side `AVG()` that updates as votes change. `ratings/{perfumeId}` stores `count` and `sum`, and the `api` function updates them together with the user's vote inside a transaction (`functions/api.py`), because two concurrent votes would otherwise lose one (see [Concurrency load test](#concurrency-load-test)) | `SELECT AVG(stars), COUNT(*) FROM votes WHERE perfume_id = $1`: always right, no denormalised counters |
| **Joins** (wishlist with perfume name and photo) | No joins. Each `users/{uid}/wishlist/{perfumeId}` stores a copy of `name`, `brand` and `imageUrl` (`validWishlistItem` in `lib/firestore.rules`), and so do vault items. The list renders with one query, but a renamed perfume keeps its old name in existing wishlists | `SELECT ... FROM wishlist w JOIN perfumes p ON p.id = w.perfume_id`: one source of truth |
| **Composite indexes** | Every filter + order combination needs a declared index: three for the catalog filters, plus a collection-group index on `wishlist.perfumeId` so `onPerfumePriceDrop` can find every user who wants a perfume (`firestore.indexes.json`). A missing index is a runtime error | The planner can combine indexes or scan; a missing index is slow, not an error |
| **Text search** | Not supported: the search downloads `catalog/searchIndex` once and searches in memory | `ILIKE` or full-text search (`tsvector`) |
| **Geo queries** | Geohash cells and an `in` query inside `nearbyStores` | PostGIS `ST_DWithin` |

**Trade-off.** With PostgreSQL the average would be a plain `AVG()` and the duplicated fields would disappear, but plain Postgres has no client listeners and no per-document rules: every read would go through an API that checks permissions, and real-time updates would need extra infrastructure. Supabase adds Realtime and row-level security on top of Postgres, but moving to it would mean rewriting the data layer, the rules and the functions.

## Location: GPS, network and the fused provider

A phone can work out where it is in three ways, and they trade accuracy for speed and battery:

| | How it works | Accuracy | Battery and speed | Works indoors |
|---|---|---|---|---|
| **GPS (GNSS)** | Times the signals of navigation satellites | 3–10 m outdoors; poor or none indoors and between tall buildings | The most expensive: the receiver stays on, and a cold start can take from seconds to a minute | Barely |
| **Network** | Looks up nearby Wi-Fi access points and cell towers in a database (a desktop browser may also use the IP address) | 20–100 m with Wi-Fi in a city; hundreds of metres to kilometres with cell towers only | Cheap and fast, but needs a connection and a mapped area | Yes |
| **Fused provider** | Android's Fused Location Provider (Google Play services) mixes GPS, Wi-Fi, cell and motion sensors, and keeps a recent fix that apps can reuse | Whatever the requested priority asks for: high (~10 m, uses GPS), balanced (~100 m), low power (~10 km, city level), passive (only fixes other apps asked for) | Turns GPS on only when the priority needs it | Yes |

**When to use each.** GPS is for turn-by-turn navigation, tracking a run or anything that needs metres. Network location is enough for "what is around me" at street or neighbourhood scale, and it is the only one that works well indoors. On Android the fused provider is the sensible default, because it chooses the source for the accuracy you ask for and reuses fixes; asking for GPS directly only makes sense when you need raw satellite data.

**What this app does.** Shops are searched within 2 km or more, so street-level accuracy is plenty. `LocationService` asks `geolocator` for `LocationAccuracy.medium`, which on Android maps to the fused provider's *balanced* priority (~100 m, Wi-Fi and cell, no GPS). `low` was considered and rejected: it maps to *low power*, which Google describes as city-level (~10 km), too coarse for the first 2 km radius. The Android manifest only declares `ACCESS_COARSE_LOCATION`, so the system may hand out an approximate position anyway, and the app works with it. On web, `medium` keeps `enableHighAccuracy` off, so the browser uses network location. If no position arrives in 15 seconds (`Future.timeout`, applied the same way on every platform), the app tries the last position Android has cached and otherwise offers the area of the previous search.

## Distance ranking in an isolate

The list under the map orders the shops by their distance to the user. The work is split like this:

- **In the Cloud Function (server, Python):** the geohash query, the radius filter and choosing the 5 closest shops. This is where the real work is, since it has to look at every shop near the user.
- **In an isolate (Android):** recomputing the distance from the user to each of those shops (haversine formula) and sorting them. The isolate reports its progress to the UI through a `SendPort`; the list shows it as a progress bar. The code is in `lib/services/map_services/distance_ranking/`.
- **On the main thread:** everything else, and the same ranking on web, because the browser has no Dart isolates (`dart:isolate` does not exist there). A conditional import picks `ranker_native.dart` or `ranker_web.dart`; the web version yields to the browser every 50 shops so the bar can repaint.

**Why, if 5 shops do not need it.** Sorting five (or twenty) items takes microseconds; running it in an isolate is not about speed. It was built to measure the real cost of an isolate and to know where the threshold is. Average of 20 runs on a desktop PC (`flutter test`, Dart VM), total time including starting the isolate and copying the data both ways:

| Points | Main thread | Isolate |
|---:|---:|---:|
| 5 | 0.02 ms | 0.27 ms |
| 20 | 0.02 ms | 0.41 ms |
| 1,093 (every shop in Spain) | 0.42 ms | 1.65 ms |
| 100,000 | 61 ms | 93 ms |

The isolate is always slower end to end, because spawning it and copying the list costs a fraction of a millisecond. It only pays off once the work on the main thread would no longer fit in a frame (16 ms at 60 fps): at 100,000 points the main thread would freeze the UI for about four frames, while the isolate keeps it responsive. For 5 shops the isolate is pure overhead, and the measurement shows exactly how much. A first version sent one progress message per point and was nine times slower than the main thread at 100,000 points; the ranking now reports at most 100 updates (one per 1%).

## Bottle photos

Each bottle in the vault can carry a photo taken by its owner. It is added from the edit sheet and replaces the catalog image on the back of the card.

- **Picking.** Camera or gallery through `image_picker`; a desktop browser only gets the gallery. The camera permission is requested with `permission_handler` when the camera is chosen, not before. If it is refused, the sheet explains how to allow it and offers a button to the app settings. The gallery needs no permission on Android: Android 13+ opens the system Photo Picker and older versions the system file picker, so the app never reads the photo library itself.
- **Compression.** A phone photo weighs several MB and a Firestore document is limited to 1 MiB, so the photo is shrunk before saving. On Android the `image` package decodes it, applies its EXIF rotation, resizes it to 400 px wide and encodes it as JPEG at quality 70. Decoding a full-size photo is heavy, so all of it runs inside `Isolate.run` while the sheet shows a spinner and keeps responding. If the result is still too large, the quality drops in steps down to 30. Formats the package cannot decode, such as HEIC, are rejected with a message. Browsers have no Dart isolates, so on web the picker does the resizing itself (`maxWidth: 400`, `imageQuality: 70`, done by the browser) and the app only checks the size. The code is in `lib/services/photo_services/image_compression/`, with the same conditional import as the distance ranking.
- **Storage.** The JPEG is saved as Base64 text in the `userBottlePhoto` field of the vault document, under 300,000 characters (about 220 KB of JPEG, usually much less), a limit the security rules enforce too. Base64 makes it a third larger, but the photo lives in the same document as the bottle: it syncs across devices with the rest of the data and needs no extra service. The model decodes it once per snapshot, not on every rebuild. The trade-off is that every update of the vault stream downloads the photos again; if vaults become public or bottles get several photos, the photo will move to Cloud Storage, and only `VaultService` and the model would change.
- **Lost photos.** Android may close the app while the camera is open. Before opening it, the app saves the bottle id with `shared_preferences`; the next time the vault opens, `retrieveLostData()` returns the photo and the app finishes compressing and saving it.

## Google sign-in

- **Android** uses `google_sign_in` 7: the native account picker returns an ID token, which is exchanged for a Firebase credential (`GoogleAuthProvider.credential`). Google only accepts it if the Android app registered in Firebase has the fingerprints of the key that signed the build:
  - Get the SHA-1 and SHA-256 with `cd android && ./gradlew signingReport` (variant `debug`), or with `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android`.
  - Add both in Firebase console > Project settings > Your apps > Android app (`com.perfuvia.app`) > Add fingerprint, then download `google-services.json` again.
  - With the fingerprint, Firebase creates the **Android OAuth client** (package name + SHA-1) in Google Cloud. `google-services.json` also carries the **web OAuth client ID**, which `google_sign_in` uses as its server client ID so the ID token is issued for Firebase.
  - Every machine that builds the app needs the same debug keystore or its own fingerprint registered. A release build signed with another key (Google Play) needs its own fingerprints too.
- **Web** uses Firebase Auth's `signInWithPopup` with `GoogleAuthProvider`, which works with the web OAuth client that Firebase created. Every domain that serves the app must be in Authentication > Settings > Authorized domains: `localhost`, `parfumdex.web.app` and `perfuvia.com`.
- **Cancel and errors.** Closing the picker (Android) or the popup (web) returns to the login screen with no error. A blocked popup and other failures show a message.
- **Account and profile.** The first Google sign-in creates the profile in `users/{uid}`; later sign-ins read the existing one.
- The fingerprints and client IDs are not secrets, but the files that carry them (`google-services.json`, `firebase_options.dart`) stay out of Git (see [Configuration and credentials](#configuration-and-credentials)).

## Web deployment

The web app is live at **[perfuvia.com](https://perfuvia.com)**, served by Firebase Hosting with a custom domain (`www.perfuvia.com` redirects to it, and `parfumdex.web.app` serves the same build).

```bash
flutter build web --release --dart-define-from-file=config/dart_defines.json
firebase deploy --only hosting
```

`firebase.json` publishes `build/web` and rewrites every path to `/index.html`, so a go_router URL such as `/explore/detail/<id>` survives a page reload. It also sends security headers (HSTS, `X-Frame-Options: DENY`, `nosniff`, and a `Permissions-Policy` that only allows location and camera for the app itself).

A new domain also has to be added in three other places, or sign-in and the shop search fail only on that domain: Authentication > Authorized domains, the reCAPTCHA Enterprise key used by App Check, and the website restrictions of the web API key in Google Cloud.

## Deployment

Every piece deploys on its own. Run these from the project root (the Python virtual environment must exist in `functions/venv`; see [Getting started](#getting-started)).

**Security rules and indexes**

```powershell
firebase deploy --only firestore:rules
firebase deploy --only firestore:indexes
```

**Cloud Functions**, one at a time:

| Function | Region | Command |
|---|---|---|
| `nearbyStores` | `europe-southwest1` | `firebase deploy --only functions:nearbyStores` |
| `api` | `europe-southwest1` | `firebase deploy --only functions:api` |
| `stripeWebhook` | `europe-southwest1` | `firebase deploy --only functions:stripeWebhook` |
| `stopBilling` | `europe-southwest1` | `firebase deploy --only functions:stopBilling` |
| `onPerfumePriceDrop` | `europe-west1` | `firebase deploy --only functions:onPerfumePriceDrop` |
| `brandOfDay` | `europe-west1` | `firebase deploy --only functions:brandOfDay` |

The region is set in each function's decorator, not on the command line. The first deploy of a Firestore trigger can fail while Eventarc permissions propagate; wait a minute or two and run it again.

**Stripe secrets** (Secret Manager; the CLI asks for the value):

```powershell
firebase functions:secrets:set STRIPE_SECRET_KEY
firebase functions:secrets:set STRIPE_WEBHOOK_SECRET
```

Then redeploy `api` and `stripeWebhook` so they pick up the new version.

**WebSocket server (Cloud Run)**

```powershell
gcloud run deploy perfuvia-live --source server --region europe-southwest1 --allow-unauthenticated --max-instances 1 --min-instances 0 --timeout 3600 --set-env-vars PUBLISH_SECRET=<secret>
```

The flags are explained in [`server/README.md`](server/README.md#deploy-cloud-run).

**Connecting the price-drop trigger to the WebSocket server.** `onPerfumePriceDrop` reads two variables from `functions/.env` (git-ignored) at deploy time:

```
WS_PUBLISH_URL=https://perfuvia-live-<hash>.europe-southwest1.run.app
WS_PUBLISH_SECRET=<the same value as PUBLISH_SECRET>
```

Without them the trigger still saves alerts and sends pushes; it only skips the live update. Redeploy `onPerfumePriceDrop` after changing them. The same file can hold `API_REQUIRE_APP_CHECK=0` and `ALLOW_UNSAFE_MODE=1` for the load test: remove both before deploying `api` to production.

**Web app with live updates.** The WebSocket URL (`LIVE_WS_URL`) comes from `config/dart_defines.json`; without it the app works without live updates:

```powershell
flutter build web --release --dart-define-from-file=config/dart_defines.json
firebase deploy --only hosting
```

### Health checks and logs

- **API:** `GET https://europe-southwest1-parfumdex.cloudfunctions.net/api/health` returns `{"status":"ok","time":...,"firestore":"ok"}`, or a 503 with `"status":"degraded"` if Firestore does not answer.
- **WebSocket server:** `GET https://perfuvia-live-<hash>.europe-southwest1.run.app/health` returns `{status, connections, rooms}`.

```powershell
curl.exe https://europe-southwest1-parfumdex.cloudfunctions.net/api/health
```

**Logs.** Every function writes one JSON line per request or event, with `severity`, status and timings and never tokens or request bodies, so Cloud Logging can filter them.

- Firebase console → Functions → (function) → Logs, or Google Cloud console → Logging → Logs Explorer.
- From the terminal: `firebase functions:log --only api` (or any other function name).
- WebSocket server: Cloud Run → `perfuvia-live` → Logs, or `gcloud run services logs read perfuvia-live --region europe-southwest1`.

## Cost safeguards

The backend is pay-as-you-go, so a bug or abuse could turn into a bill. Several independent layers keep that from happening:

- **Automatic shut-off.** A Cloud Billing budget publishes to Pub/Sub when it is exceeded, and the `stopBilling` function (`functions/billing_guard.py`) detaches billing from the project. The app stops instead of running up costs.
- **Usage alerts.** Cloud Monitoring alerts on Firestore reads and writes warn early and, past a higher threshold, trigger the same shut-off.
- **Spend caps** per service in the Firebase console.
- **Only the real app can call the backend.** App Check (Play Integrity on Android, reCAPTCHA Enterprise on web) is enforced by the `nearbyStores` function, which also requires a signed-in user and rate-limits each one.
- **No bulk downloads.** The security rules reject list queries without a `limit` or above the maximum, and the `stores` collection cannot be read from the client at all.

## Concurrency load test

Voting updates two documents (the aggregate `{count, sum}` and the user's vote) inside a Firestore transaction. The experiment in `experiments/load_test/` shows why: 50 test users vote on the same perfume at the same moment, and the script compares what Firestore stored with what was expected.

Without a transaction (`?mode=unsafe`, only enabled for the test) two requests can read the same aggregate and the second write overwrites the first: a *lost update*. With the transaction, Firestore detects the conflict and retries the late request, so every vote counts.

How to run it, and how to keep it within the project's cost alerts, is in [`experiments/load_test/README.md`](experiments/load_test/README.md). Results are saved in [`experiments/load_test/results/`](experiments/load_test/results/).

Results on 2026-12-15 (50 users, same perfume, 2 minutes between phases):

| Phase | Transaction | Requests OK | Expected count / sum | Stored count / sum | p50 / p95 latency |
|---|---|---|---|---|---|
| `safe` (first votes) | yes | 50 / 50 | 50 / 150 | 50 / 150 | 5.1 s / 8.5 s |
| `repeat` (change to 5) | yes | 50 / 50 | 50 / 250 | 50 / 250 | 4.4 s / 7.8 s |
| `unsafe` (first votes) | no | 50 / 50 | 50 / 150 | **5 / 18** | 1.5 s / 2.8 s |

Without the transaction every request answered 200, yet 45 of the 50 votes were lost from the aggregate (the 50 vote documents were written; the counter was not). With the transaction nothing was lost: conflicting votes were retried (35 and 40 retries), which is why they are slower. Fifty votes on the very same document at once is a worst case; normal traffic spreads across many perfumes.

## Donations (Stripe test mode)

Registered users can support Perfuvia with 2, 5 or 10 € and get a "Mecenas"
badge. It uses Stripe Checkout, so the payment page belongs to Stripe and the
card never touches the app; the same flow works on Android and on the web.

```
app ── POST /donations {amountEur} ──▶ api (functions/api.py + donations.py)
        ◀── {url} ──                     creates the Checkout Session and orders/{sessionId} = pending
app opens url ──▶ Stripe Checkout ──▶ user pays
Stripe ── signed checkout.session.completed ──▶ stripeWebhook
        transaction: orders/{id}.status = paid, users/{uid}.supporter = true
app listens to users/{uid} ──▶ the badge appears by itself
```

- The server only accepts 2, 5 or 10 €: the client cannot choose another amount.
- **Why a webhook and not the redirect:** anyone can open the `success_url` by
  hand, so it proves nothing. The webhook is signed with a secret that only
  Stripe and the function know (`stripe.Webhook.construct_event`); an invalid
  signature gets a 400.
- **Idempotent:** Stripe retries webhooks. The order is updated inside a
  transaction and an order that is already `paid` is left alone, so a repeated
  event never counts twice.
- The keys (`STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`) are Firebase secrets
  (Secret Manager), not in the code or in `.env`.
- Security rules: users read only their own orders; nobody can write orders or
  the `supporter`/`supportedAt` profile fields from the client.

Test it with the [Stripe CLI](https://docs.stripe.com/stripe-cli):

```powershell
stripe listen --forward-to https://europe-southwest1-parfumdex.cloudfunctions.net/stripeWebhook
stripe trigger checkout.session.completed
```

`stripe trigger` creates a session the app did not create, so the webhook
answers 200 and ignores it (no order): it checks the signature and the wiring.
The full flow is a real test payment from the profile screen with the card
`4242 4242 4242 4242` (accepted) or `4000 0000 0000 0002` (declined), any
future date and any CVC.

## Testing

| What | Command | Covers |
|---|---|---|
| Cloud Functions (Python) | `cd functions; venv\Scripts\python -m unittest -v` | Pure logic of ratings, donations, price alerts, brand of the day and nearby search. No emulator needed |
| WebSocket server (Dart) | `cd server; dart test` | Message protocol and rooms |
| Flutter app | `flutter test` (and `flutter analyze`) | Distance ranking and catalog list helpers |

**API by hand: Bruno.** [`bruno/perfuvia-api/`](bruno/perfuvia-api/README.md) is a [Bruno](https://www.usebruno.com/) collection with every route of `api`, including a 400 (`{"stars":7}`) and a 401 (no token), each with a test on the expected status. Its README explains how to get a session token and an App Check debug token.

**Concurrency.** The [load test](experiments/load_test/README.md) sends 50 simultaneous votes on one perfume, with and without a transaction (see [Concurrency load test](#concurrency-load-test)). [`experiments/price_drop/`](experiments/price_drop/README.md) lowers a price to fire `onPerfumePriceDrop` end to end.

**Security review.** The Claude Code subagent [`.claude/agents/lying-client-reviewer.md`](.claude/agents/lying-client-reviewer.md) reviews the functions, the rules and the WebSocket server by asking "what if the client lies?". Its latest report is [`docs/security-review.md`](docs/security-review.md): what is protected, with file and line, and the accepted risks listed under [Known limitations](#known-limitations).

## Getting started

### Prerequisites

- Flutter SDK (run `flutter doctor` and fix anything it reports) and Dart as required by `pubspec.yaml`.
- Google Chrome for web; Android Studio with an emulator (or a device) for Android.
- A Firebase project (see below).

### 1. Clone and install

```bash
git clone https://github.com/DanielMartinCordero/Perfuvia.git
cd Perfuvia
flutter pub get
```

### 2. Firebase configuration files

These files are **not in version control** and the app does not compile without the first one:

| File | Purpose |
|---|---|
| `lib/firebase_options.dart` | Firebase options per platform, imported by `main.dart` |
| `android/app/google-services.json` | Android Firebase config |
| `ios/Runner/GoogleService-Info.plist` | iOS only; not used |

Choose one:

- **Use the maintainer's project:** ask the maintainer for the two files and place them at the paths above.
- **Use your own Firebase project:**
  1. Create a Firebase project and enable **Authentication > Email/Password/Google** and **Firestore Database**.
  2. Install the FlutterFire CLI and run `flutterfire configure --platforms=android,web`.
     When asked for the Android package name, use `com.perfuvia.app`, or change `applicationId` in `android/app/build.gradle.kts` to match the one you register.
  3. Publish the rules in `lib/firestore.rules` and the composite indexes in `firestore.indexes.json` with `firebase deploy --only firestore`. The indexes take a few minutes to build; until then the catalog filters show an error.
  4. Load the perfume shops: in `tools/stores`, run `npm install`, then `node seed_stores.mjs <shops.json>` to preview and add `--upload` to write them (same service-account key, saved as `tools/stores/serviceAccountKey.json`). Then deploy the function (it needs the Blaze plan). It is written in Python 3.14: in `functions`, create the virtual environment the Firebase CLI expects with `py -3.14 -m venv venv` (macOS/Linux: `python3.14 -m venv venv`), install the dependencies with `venv\Scripts\pip install -r requirements.txt` (macOS/Linux: `venv/bin/pip`), then run `firebase deploy --only functions` from the project root.
  5. Load the catalog with the seeder in `tools/seeder` (`npm install`, then `npm run dry-run` and `npm run seed`). It needs a service-account key at `tools/seeder/serviceAccountKey.json` and a perfumes JSON file (default `data/perfumes_demo.json`, or pass `--data <file>`); both are git-ignored, and the demo dataset is not in the repo. It writes both `perfumes` and `catalog/searchIndex`. The catalog list reads `perfumes`, but the search reads the index, so a perfume added by hand in the console appears in the list and not in the search results.

### 3. Run

No URL is written in the code: the API, Wikipedia and WebSocket addresses come from `config/dart_defines.json` at build time. Copy the example once (it already holds the public production values) and pass the file on every run:

```bash
cp config/dart_defines.example.json config/dart_defines.json   # Windows: copy config\dart_defines.example.json config\dart_defines.json

# Web
flutter run -d chrome --dart-define-from-file=config/dart_defines.json

# Android: start an emulator, then run
flutter emulators
flutter emulators --launch <emulator_id>
flutter run --dart-define-from-file=config/dart_defines.json
```

| Key | What it is | If it is empty |
|---|---|---|
| `API_BASE_URL` | The `api` Cloud Function | Voting and donating show "Falta la dirección de la API" |
| `WIKIPEDIA_BASE_URL` | Wikipedia REST API, `{lang}` is replaced by `es` or `en` | The brand of the day shows no summary |
| `LIVE_WS_URL` | The WebSocket server | No live viewers or live price drops |

`config/dart_defines.json` is git-ignored so each developer can point at their own backend (for example the emulator) without touching the code.

If you change flow-level code (sign-up, navigation) while running, do a full restart; hot reload does not always apply it.

App Check is enforced by the `nearbyStores` function, and reCAPTCHA Enterprise does not issue valid tokens on localhost. For web debug runs, register a debug token once in Firebase console > App Check > (web app) > Manage debug tokens and pass it on every run: `flutter run -d chrome --dart-define-from-file=config/dart_defines.json --dart-define=APPCHECK_DEBUG_TOKEN=<token>`. On Android debug builds the SDK prints its own debug token in Logcat the first time; register that one for the Android app.

Voting on perfumes goes through the `api` HTTP function at `API_BASE_URL`; to use the emulator, set it to `http://127.0.0.1:5001/parfumdex/europe-southwest1/api` in `config/dart_defines.json`.

### 4. Check

```bash
flutter analyze
flutter test
# Cloud Function logic (no emulator needed)
cd functions && venv\Scripts\python -m unittest -v
```

The WebSocket server tests, the Bruno collection, the load test and the security review are described in [Testing](#testing).

## Using the app

1. **First launch:** swipe through the three onboarding pages, or skip. It is not shown again.
2. **Register** with an email, a display name and a password (6 or more characters), or **sign in** if you already have an account.
3. **Catalog tab:** browse the grid in alphabetical order and tap **Cargar más** at the end for the next 48, narrow it with the genre and season chips, or use the search bar (name, brand or note). Tap a perfume to open its detail.
4. **Detail:** see notes, seasons and offers, rate it from 1 to 5 stars (tap your star again to remove the vote), and tap **Añadir a mi armario** (add to my wardrobe) to add it to your vault. Duplicates are blocked, and the free tier allows 5 perfumes.
5. **Vault tab:** your perfumes, updated in real time. Tap **Últimos 30 días** to see only the ones added in the last 30 days. A brand-new account shows an empty state with a shortcut to the catalog. Edit a bottle to add a photo from the camera or the gallery; flip the card to see it.
6. **Nearby shops:** at the bottom of a perfume detail, tap **Ver perfumerías cercanas** and allow location. Tap a marker or a row of the list to open the shop card.
7. **Profile tab:** edit your display name, delete the saved search area, or sign out.

## Configuration and credentials

- Credentials and per-project Firebase files are excluded by `.gitignore` (see the table above). Never commit service-account keys.
- **Onboarding flag:** whether onboarding was already seen is stored locally with `shared_preferences` (see `lib/services/preferences_service.dart`). To see onboarding again, clear the app data (Android) or the site data (web).

## Known limitations

- Display names are not unique.
- If creating the profile document fails right after sign-up, the account exists without a profile and the profile screen shows an error.
- The 5-perfume free limit is enforced by the security rules through fixed document ids (`slot1`..`slot5`). Bottles created before that change keep their random ids and do not take a slot.
- Catalog images are external URLs; some may be unavailable. Their host does not allow CORS, so on web each image is drawn as an HTML `<img>` element, which makes scrolling heavy when many are on screen. Hosting the images ourselves with CORS would remove this.
- Web debug mode is much slower than release; judge scrolling with `flutter run -d chrome --release`.
- iOS is not configured.
- Opening hours of the nearby shops come from OpenStreetMap as a typical week, so public holidays and seasonal changes are not reflected, and a slot that crosses midnight is not detected as open.
- The map uses the public OpenStreetMap tile server, which is not meant for production traffic.
- **Push notifications are Android only.** The web app does not register devices, so on web a price drop is only seen live, through the WebSocket, while that perfume is open.
- **The WebSocket server runs as a single instance** (`--max-instances 1`), because rooms live in memory. It allows 500 connections in total, with no per-IP cap and no per-connection message limit, so one script could fill it or inflate a viewer count. Listeners are not authenticated; they only receive public data.
- **Public `GET` routes of `api` are not cached.** `GET /perfumes/{id}/rating` and `GET /health` need no session, and each call costs one Firestore read; only `max_instances` bounds them.
- **The API URL is fixed at build time** (`API_BASE_URL` in `config/dart_defines.json`). Moving the function to another region or project needs a new build.
- **Stripe is in test mode.** No real money moves; going live needs live keys, a live webhook and Stripe account verification.
- **Rate limits are per instance and in memory**, so the real cap is up to the limit times `max_instances`, and it resets when an instance restarts.
- **App Check on `api` can be turned off** with `API_REQUIRE_APP_CHECK=0` in `functions/.env` (for the load test). Deploying with that value would leave writes protected only by the session token.
- **Ratings are hidden below 10 votes,** so most perfumes show "few ratings yet" until the catalog has more users.
- **The brand summary depends on Wikipedia,** called from the client. If it has no article for a brand, the card says so; if it is down, the card retries once and then shows an error with a **Reintentar** button.
- **Revoked sessions keep working until the token expires** (up to an hour), because the API does not check revocation.
- **Cold starts.** The first call to a function after idle time takes a few seconds (`min_instances=0` everywhere, to keep idle cost at zero).
- The remaining findings of the security review, with proposed fixes, are in [`docs/security-review.md`](docs/security-review.md).

## License

Not specified yet.

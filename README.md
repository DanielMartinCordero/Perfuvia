# Perfuvia

A mobile and web app for fragrance collectors: browse a catalog of ~1,000 perfumes, keep a personal vault of the bottles you own, find nearby perfume shops and get alerts when a perfume you want drops in price.

**Live demo:** [perfuvia.com](https://perfuvia.com) · Android and Web

## Features

- Catalog with pagination, genre and season filters, and instant search by name, brand or note
- Personal vault with bottle photos, updated in real time
- Nearby perfume shops on a map (OpenStreetMap data, ~1,100 shops in Spain)
- Ratings, price-drop push notifications and live viewer counts
- Email and Google sign-in, donations with Stripe (test mode)

## Tech stack

| Layer | Technology |
|---|---|
| App | Flutter (Android, Web), go_router |
| Backend | Firebase: Auth, Cloud Firestore, Cloud Functions (Python), App Check, Hosting |
| Realtime | WebSocket server in Dart on Cloud Run |
| Payments | Stripe Checkout + signed webhook |

## Architecture

```mermaid
flowchart LR
  APP[Flutter app] -- HTTP / callable --> FN[Cloud Functions]
  APP -- reads / listens --> FS[(Firestore)]
  FN --> FS
  FS -- trigger --> PUSH[Price-drop alerts + FCM]
  APP <-- WebSocket --> WS[Live server]
  APP --> STRIPE[Stripe] -- webhook --> FN
```

Highlights:

- **Server-side logic where it matters:** ratings use a transaction (a load test with 50 concurrent votes lost 45 without it), shop search runs in a Cloud Function so the shop collection cannot be downloaded, and payments are confirmed only through Stripe's signed webhook.
- **Geo search on Firestore** with geohash cells, since Firestore cannot query by radius.
- **Cost safeguards:** capped instances, rate limits, App Check, and an automatic billing shut-off.

## Getting started

```bash
git clone https://github.com/DanielMartinCordero/Perfuvia.git
cd Perfuvia
flutter pub get
cp config/dart_defines.example.json config/dart_defines.json   # Windows: copy config\dart_defines.example.json config\dart_defines.json
flutter run -d chrome --dart-define-from-file=config/dart_defines.json
```

Running it needs a Firebase project with Authentication, Cloud Firestore and the Cloud Functions in `functions/` deployed. The config files (`lib/firebase_options.dart`, `android/app/google-services.json`) are not in the repo: generate your own with `flutterfire configure` or ask the maintainer. Security notes are in [docs/security-review.md](docs/security-review.md).

## License

Not specified yet.

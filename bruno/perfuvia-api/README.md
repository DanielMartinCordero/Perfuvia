# Perfuvia API: Bruno collection

Requests for the `api` Cloud Function
(`https://europe-southwest1-parfumdex.cloudfunctions.net/api`), each with a
test that checks the expected status code.

| # | Request | Session | Expected |
|---|---|---|---|
| 1 | `GET /health` | no | 200 |
| 2 | `GET /perfumes/{{perfumeId}}/rating` | no | 200 |
| 3 | `POST /perfumes/{{perfumeId}}/rating` `{"stars":4}` | yes | 200 |
| 4 | `DELETE /perfumes/{{perfumeId}}/rating` | yes | 200 |
| 5 | `POST /donations` `{"amountEur":5}` | yes | 200 + Checkout URL |
| 6 | `POST /perfumes/{{perfumeId}}/rating` `{"stars":7}` | yes | 400 |
| 7 | `POST /perfumes/{{perfumeId}}/rating` without headers | no | 401 |

## Setup

1. Open this folder in [Bruno](https://www.usebruno.com/) and select the
   **production** environment.
2. Set `perfumeId` to the id of a document that exists in `perfumes`.
3. Fill in the two secret variables, `idToken` and `appCheckToken`, as
   described below. Bruno keeps secret values on your machine and never
   writes them to these files. Do not commit tokens.

Calls 3 to 6 need a **registered** account: anonymous (guest) sessions get a
401. Voting is limited to 5 per minute and donating to 3 per minute (429
after that).

## Getting `idToken`

It is the Firebase Auth ID token of the signed-in user, and it lasts one hour.

- From the app: run a debug build signed in with a test account and print
  `await FirebaseAuth.instance.currentUser!.getIdToken()`. Remove the print
  afterwards.
- Without the app: call the Auth REST API with the project's web API key
  (`lib/firebase_options.dart`) and a test account:

  ```
  POST https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=<WEB_API_KEY>
  {"email": "<test account>", "password": "<password>", "returnSecureToken": true}
  ```

  Copy the `idToken` field from the response.

## Getting `appCheckToken` (debug provider)

The API rejects writes without a valid App Check token. To test, use the
debug provider:

1. Run the app in debug mode with the App Check debug provider enabled. On
   web, set `self.FIREBASE_APPCHECK_DEBUG_TOKEN = true;` before Firebase
   loads, then look for the debug token in the browser console. On Android,
   look for `DebugAppCheckProvider` in `adb logcat`.
2. Register that debug token in the Firebase console: App Check → Apps → the
   app's menu → Manage debug tokens.
3. Copy the App Check token the app sends in the `X-Firebase-AppCheck` header
   (for example from the browser's Network tab). It lasts about an hour.

Revoke debug tokens in the console when you are done testing.

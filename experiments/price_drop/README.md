# Price drop demo (experiment)

`drop_price.py` lowers the price of one store's offer of a perfume, with the
Admin SDK. Saving the perfume fires the Firestore trigger
`onPerfumePriceDrop` (`functions/price_alerts.py`), which:

1. compares the best in-stock price before and after the change;
2. if it went down, finds every wishlist entry of that perfume
   (collection group query on `wishlist.perfumeId`);
3. for each entry that passes `should_notify` (price dropped, reaches the
   user's target price if any, lower than the last notified price), writes
   `users/{uid}/alerts/{id}`, updates `lastNotifiedPrice` and sends a push to
   the tokens in `users/{uid}/devices`.

## Try it

1. Sign in on an Android phone with a registered account, allow
   notifications and add a perfume to the wishlist (optionally with a target
   price).
2. Run, from this folder (PowerShell):

```powershell
python -m venv .venv
.venv\Scripts\pip install -r requirements.txt
$env:GOOGLE_APPLICATION_CREDENTIALS = "<path to the service account key>"
.venv\Scripts\python drop_price.py --perfume <perfumeId> --store <storeName> --price <new price>
```

3. The notification arrives in a few seconds. Tapping it opens the perfume.
   With the app open, it shows as a snackbar with a "Ver" action.

It writes to the real database: put the price back afterwards with the same
command. Raising a price never sends anything, and the same lower price is not
notified twice (`lastNotifiedPrice`).

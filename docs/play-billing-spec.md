# Selling wallet balance through Google Play Billing (Android)

Hand this to whoever owns the site files. The app side is ours; the verify route, the ledger and the
refund path are the site's. Nothing here changes transfers, withdrawals or any other wallet
operation: those stay exactly as they are and must not go through Play Billing.

## Why

Google's payments policy treats a wallet top-up on Android as an in-app purchase, and virtual gifts
do not qualify for the tip exemption because they render on stream. The alternative billing
programmes do not cover Egypt, so on Android the app sells balance through Play Billing and through
nothing else: no card, no bank transfer, no link, no message pointing anywhere else to pay. The
website keeps every method it has today.

## Products

Consumable products, one per pack, created in Play Console. The ids are the contract; the app reads
its list from the site so a new pack does not need an app release.

| Product id | Credit to the wallet | Price |
| --- | --- | --- |
| `wallet_pack_50` | 50 EGP | set in Play Console |
| `wallet_pack_100` | 100 EGP | set in Play Console |
| `wallet_pack_250` | 250 EGP | set in Play Console |
| `wallet_pack_500` | 500 EGP | set in Play Console |

Two rules that come from Play and cannot be argued with:
- The price is whatever Play Console says. The app may display it and must not compute it.
- The credit is the site's own mapping above. The client never says how much to credit.

The packs must be **consumable**: after a purchase is credited, the app consumes it so the same
product can be bought again.

## What the app does

1. `GET feed/wallet/play/products` once when the wallet screen opens: the site answers the enabled
   packs, `[{product_id, credit, currency}]`. A pack that is not in that list is never offered.
2. The person picks a pack; the app starts the Play purchase for that product id.
3. On `purchased`, the app posts to `POST feed/wallet/play/verify`:

```
{ "product_id": "wallet_pack_100",
  "purchase_token": "<Google purchaseToken>",
  "order_id": "<purchaseID from the client, may be empty>",
  "package_name": "site.alsrori.app" }
```

4. The site answers, and only then does the app consume the purchase:

```
200 { "status": "success",
      "data": { "credited": 100, "currency": "EGP", "balance": "1250.00",
                "already_credited": false } }
```

`already_credited: true` is a success: the token had been credited before (a retry, a restart, a
second tap). The app shows the balance and says nothing alarming.

5. If the site answers anything else, the app does not consume and does not credit anything; it
   tells the person the purchase could not be confirmed and offers to try again, which re-sends the
   same token.

## What the site must do in `feed/wallet/play/verify`

1. Authenticate the caller as it does for every other wallet route.
2. Look the product id up in its own pack table. An unknown id is refused; it never credits.
3. Call the Google Play Developer API `purchases.products.get` with the package name, the product id
   and the token, using a service account with the Play Developer API enabled. Accept only
   `purchaseState == 0` (purchased). `2` is pending and must not credit.
4. Credit the pack's own credit amount, never a number from the request, in one transaction that
   also inserts the token:

```
CREATE TABLE wallet_play_purchases (
  purchase_token VARCHAR(255) NOT NULL,
  user_id        INT NOT NULL,
  product_id     VARCHAR(64) NOT NULL,
  order_id       VARCHAR(128) NULL,
  amount_micros  BIGINT NULL,          -- what Google reported, kept for the books
  credited       DECIMAL(20,2) NOT NULL,
  state          ENUM('credited','voided') NOT NULL DEFAULT 'credited',
  created_at     TIMESTAMP NOT NULL,
  voided_at      TIMESTAMP NULL,
  PRIMARY KEY (purchase_token)
);
```

The primary key on the token is the exactly-once guarantee: the insert and the credit are one
transaction, so a duplicate token loses the insert and the credit never happens twice. A duplicate
returns 200 with `already_credited: true` and the current balance.

5. Acknowledge the purchase with `purchases.products.acknowledge` once it is credited. Unacknowledged
   purchases are refunded by Google after three days, which would take the money back after the
   balance was spent. If the site prefers, it can answer and let the app acknowledge; one of the two
   must, and the site knowing the credit landed is the safer place for it.

## Refunds and voids

Google does not call a webhook on its own. Either one of these, or both:

- Real-time developer notifications: a Pub/Sub topic on the Play Console, subscribed by the site, for
  `purchases.products` voided and refunded events. On `voided`, find the row by token and debit the
  `credited` amount in one transaction with `state='voided'`. Debit once: a second notification for
  the same token finds `state='voided'` and does nothing.
- A daily reconciliation job that re-reads the last 30 days of tokens through
  `purchases.products.get` and voids anything Google now reports as cancelled.

What to do when the balance has already been spent is the site's decision, not the app's: the honest
options are a negative balance or a flagged account. It must not silently leave the money.

## Refusals the app handles

| Answer | What the app does |
| --- | --- |
| 200 with `already_credited` | shows the balance, consumes, no error |
| 400 unknown product, 400 not purchased | tells the person it could not be confirmed, no credit, no consume |
| 409 token belongs to another account | the same, and the app reports it rather than retrying |
| 5xx or timeout | offers to try again with the same token |

## What must not exist in the Android build

The bank-transfer receipt screen, its route, and any text or button that suggests paying anywhere
other than Play. They are compiled out of the Android build by a `dart-define`, not hidden behind a
runtime check, so the string is not in the binary. The website keeps all of its own methods.

# Cafe POS server API

What a server must do for the app to work with it. The app side is finished:
once a server follows this page, link it by building the app with its address.

```
flutter build web --dart-define=API_URL=https://api.example.com
```

Without `API_URL` the Android app keeps its own records on the tablet
(`lib/api/local_db.dart`, which follows the rules below and is a working example of
them), and the web preview runs on sample data.
`bootstrap-example.json` beside this file is a full, valid answer to
`GET /bootstrap`, and can be used to fill the first database.

## Rules for every request

- All paths start with `/api/v1`. Bodies are JSON in both directions.
- Money is a whole number of **centavos**: ₱140.00 is `14000`. Only `unitCost`
  may have decimals (centavos per gram, ml or piece).
- Times are ISO 8601 in UTC: `2026-12-13T02:15:00.000Z`. Dates are `2026-12-13`.
- The app makes the ids. They are text: new ones are UUIDs, and cup ids start with `cup`.
- **A request can arrive twice** when the connection drops before the answer.
  A `POST` with an id that is already saved must change nothing and answer 200
  with the saved record. `PUT` replaces, or creates when the id is new.
  Deleting something already gone is also 200.
- The app sends one request at a time, in the order things happened.
- Each request must be saved completely or not at all (one database transaction).
- Success is any 2xx; only `POST /orders` has an answer the app reads.
- Errors should carry a reason to show the cashier: `{"message": "..."}`.
  - 401, 408, 429 and 5xx: the app keeps trying, every 5 to 60 seconds.
  - Other 4xx: the app stops, and lists the change in Settings > Data.
- For the web version the server must allow the app's address through CORS:
  methods `GET, POST, PUT, DELETE`, header `Content-Type`
  (and `Authorization` once there is a login).

## GET /bootstrap?date=2026-12-13&utcOffset=480

Everything the app needs to open. `date` is today on the tablet and `utcOffset`
is its time zone in minutes (480 is Philippine time); use both to decide
where a day starts and ends.

| Field | What to send |
|---|---|
| `ingredients` | All |
| `menuItems` | All, including those with `removed: true` (past sales need their names) |
| `cupSizes` | All. If there are none, the app creates a Regular 12 oz size |
| `addOns` | All |
| `orders` | Placed today, or paid today, or not paid yet, or not yet `done`. A voided one only when placed or paid today |
| `cashMoves` | Today's, plus one of kind `opening`: the vault total at the end of the day before |
| `expenses` | From the first day of the month five months ago until now |
| `dailySales` | Same span, **not including today**: money received per menu item per day, by day of payment, after discounts. Without voided orders |
| `staff` | All |
| `lastOrderNumber` | The highest order number so far, whatever the day |
| `settings` | The last `PUT /settings`, or `{}` |
| `gcashQr` | The `data` of the last `PUT /files/gcash-qr`. Leave it out when there is none |

Order of the lists does not matter, except that ingredients, menu items and
add-ons show in the order sent. Keep the order they were created in.

## GET /cash-moves?from=2026-11-12T16:00:00.000Z&to=2026-12-12T16:00:00.000Z

For the cash history. `from` is included and `to` is not. Send only saved moves,
without the computed opening one. `before` is the sum of every move before `from`.

`{"before": 200000, "cashMoves": [...]}`

## GET /orders?from=2026-11-12T16:00:00.000Z&to=2026-11-13T16:00:00.000Z

For the list of past orders. Every order placed or paid in that time, also the
voided ones. `from` is included and `to` is not.

`{"orders": [...]}`

## Writes

| Request | Body | What the server does |
|---|---|---|
| `PUT /ingredients/{id}` | Ingredient | Save. **When `stock` is missing, keep the current stock.** When present, it was counted by hand: use it |
| `DELETE /ingredients/{id}` | | Delete. Menu items using it were already updated |
| `PUT /menu-items/{id}` | Menu item | Save, with its whole `recipe`. Removing one sends `removed: true`; it is never deleted |
| `PUT /cup-sizes/{id}` | Cup size | Save. Its cup is the ingredient with the same id, sent just before |
| `DELETE /cup-sizes/{id}` | | Delete. A separate request deletes the cup |
| `PUT /add-ons/{id}` | Add-on | Save |
| `DELETE /add-ons/{id}` | | Delete |
| `PUT /staff/{id}` | Staff | Save |
| `DELETE /staff/{id}` | | Delete |
| `POST /orders` | Order, plus `stockUsed` | Save, and subtract every `stockUsed` amount from stock |
| `POST /orders/{id}/payment` | Payment | Mark as paid. When `method` is `cash`, add a cash move: kind `sale`, the order's id, label `Order #1045`, amount `total` |
| `PUT /orders/{id}/status` | `{"status": "ready"}` | Save |
| `POST /orders/{id}/void` | Void, plus `stockBack` | Keep the order and save this as its `void`. Add every `stockBack` amount to stock. When `refund` is not 0, add a cash move: id `void-` and the order's id, kind `sale`, label `Refund for order #1045`, the same `by` and `time`, amount negative. An order that is already voided stays as it is |
| `POST /restocks` | See below | Add `amount` to stock, raise `full` to the new stock if that is higher, set `unitCost`, and save `expense` as in the next row |
| `POST /expenses` | Expense | Save. When `fromVault` is true, also add a cash move: kind `expense`, the expense's id and label, amount negative |
| `PUT /expenses/{id}` | Expense | Replace. Leave the cash moves alone: the app sends their change itself |
| `DELETE /expenses/{id}` | | Delete. Leave the cash moves alone here too |
| `POST /cash-moves` | Cash move | Save. One of kind `opening` is cash added when the day is started; send it back in `cashMoves` beside the computed one |
| `PUT /cash-moves/{id}` | Cash move | Replace. Sent when an expense paid from the vault was corrected |
| `DELETE /cash-moves/{id}` | | Delete |
| `PUT /files/gcash-qr` | `{"id": "gcash-qr", "data": "iVBOR..."}` | Save. `data` is a PNG picture in base64, up to about 1.1 MB of text |
| `DELETE /files/gcash-qr` | | Delete |
| `PUT /settings` | Settings | Save |

`stockUsed` is `{"beans": 18, "milk": 210, "cup12": 1}`. The coffee is already
being made, so do not refuse an order when stock would go below zero.

**Order numbers.** `number` is the tablet's own count. The server may give a
different one, which it must when there is more than one tablet, by answering
`{"number": 1046}`. The app then shows that number.

Restock:

```json
{
  "id": "6b0c...",
  "ingredientId": "milk",
  "amount": 1000,
  "unitCost": 12.0,
  "expense": { "id": "6b0c...", "category": "ingredients", "label": "Restocked fresh milk, 1000 ml",
               "amount": 12000, "time": "2026-12-13T02:15:00.000Z", "fromVault": true }
}
```

## Records

**Ingredient**: `id`, `name`, `unit` (`g`, `ml`, `pcs`), `stock`, `full` (the
level that counts as full), `low` (restock at or below), `unitCost`, `color`
(`#RRGGBB`), `layer` (`none`, `syrup`, `base`, `shot`: where it sits in the drawn cup),
`volume` (ml that one unit adds to the drawing).

**Menu item**: `id`, `name`, `category` (`hot`, `iced`, `other`, `pastry`), `price`,
`iced`, `icon` (`bread`, `donut`, `cookie`, `slice`), `removed`,
`recipe`: list of `{ingredientId, amount}` for a 12 oz cup.

**Cup size**: `id`, `label`, `ounces`, `extra` (added to the price, may be negative).

**Add-on**: `id`, `name`, `price`, `ingredientId`, `amount`.

**Staff**: `id`, `name`, `role` (`owner`, `cashier`), `salt`, `pinHash`, `recoveryHash` (may be `null`).
Keep the hashes as sent; the PIN itself never leaves the tablet.

**Order**: `id`, `number`, `time`, `customer` (may be empty), `cashier` (name), `status`
(`preparing`, `ready`, `done`), `payment` (`null` until paid), `void` (`null` unless
voided), `stockUsed` (what it took from stock when it was placed; may be missing), `lines`.
Each line: `itemId`, `name`, `basePrice`, `size` (a copy of the cup size, `null` for
pastry), `sweetness` (percent), `addOns` (copies), `quantity`, `total`.
Keep the copies as sent; later price changes must not change old orders.

**Payment**: `paidAt`, `method` (`cash`, `gcash`, `card`), `discount`, `tendered`, `total`.

**Void**: `time`, `by` (the owner who allowed it), `reason`, `refund` (cash that went back
out of the vault, 0 when none). A voided order keeps its payment but is no sale.

**Cash move**: `id`, `kind` (`opening`, `sale`, `expense`, `count`, `other`), `label`,
`amount` (negative when money leaves), `time`, `by` (who recorded it, may be empty).

**Expense**: `id`, `category` (`ingredients`, `salaries`, `rent`, `utilities`, `other`),
`label`, `amount`, `time`, `fromVault`, `by` (may be empty).

**Settings**: `payLater`, `methods` (accepted besides cash), `discountOn`,
`discountPercent`, `lockMinutes` (0 is never), `receipt`: `shopName`, `address`, `footer`, `paperMm`,
`autoPrint`, `openDrawer`.

## Not decided yet

- **Login to the server.** The PIN only opens the app; it does not protect the server.
  `CafeApi` takes `headers` that go with every request, ready for a token.
  Never put a password or secret in `API_URL` or the build: anyone can read a web app's files.
  Do not put the server on the open internet before there is a login.
- **More than one tablet.** Each tablet sees the others' changes only after
  Settings > Data > Reload from server.
- **Saving on the tablet.** Unsent changes are held in memory and are lost if the
  app is closed or refreshed while offline.

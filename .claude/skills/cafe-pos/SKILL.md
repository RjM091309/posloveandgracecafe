---
name: cafe-pos
description: Project knowledge for the Love & Grace Cafe POS (Flutter). Read it before any work in this repo - changing or explaining the code, running it on the web, building or updating the Android APK, signing, versioning, pushing to GitHub, or touching orders, stock, vault, staff, printing, saved data or the server API.
---

# Love & Grace Cafe POS

A Flutter point of sale for one cafe. The real target is an Android tablet; the
web build is for previewing. The owner writes in Taglish: answer the same way,
in plain words.

## Commands

Run from the project root.

| Task | Command |
|---|---|
| Web preview | `flutter run -d chrome` |
| Check | `flutter analyze` and `flutter test` (both must pass before a build or push) |
| APK | `flutter build apk --release` → `build/app/outputs/flutter-apk/app-release.apk` |
| With a server | add `--dart-define=API_URL=https://...` to run or build |

Web preview addresses: `?fresh` shows a new install, `?tab=2` opens a screen directly.
Sample logins exist only in the preview: the PINs are in `_seed()` in `lib/store.dart`.
A new tablet has no staff and asks for the first owner.

The PC has no working Python and no `gh`. Use Node for scripts.

## Where data lives

`main()` in `lib/main.dart` picks one:

| Build | `CafeStore.api` | Data |
|---|---|---|
| `API_URL` set | `CafeApi` | On the server described in `docs/api.md`. The repo has no server |
| Android or Windows, no `API_URL` | `LocalDb` | SQLite file `cafe.db` on the device |
| Web, no `API_URL` | `null` | Sample data in memory, lost on refresh |

On Android, `LocalDb.saveCopy` also puts a JSON copy in `Documents/Love and Grace Cafe` through `lib/api/backup_folder.dart` and `Copies.kt`: 20 seconds after the first start of a day, after a cash count, when the app goes to the background, and before a restore. It keeps one file a day, 14 files. Each install has its own mark in the file name, so a reset app never replaces older copies. The files survive an uninstall, but not a lost tablet; "Save a backup" in Settings > Data is for that. **Writing to Documents is not yet tried on a real tablet.**

## Code map

- `lib/store.dart`: `CafeStore`, all state and business rules. Widgets get it with `Cafe.of(context)`.
- `lib/models.dart`: data classes, `peso()`, ids.
- `lib/api/shop_data.dart`: JSON for every model.
- `lib/api/cafe_api.dart`: `ShopApi`, the server client, and `Outbox`, which sends changes in order.
- `lib/api/local_db.dart`: answers the same requests as the server, from SQLite.
- `lib/theme.dart`: colors `C`, text styles `T`. `lib/widgets/common.dart`: shared parts such as `Panel` and `ScreenFrame`.
- `lib/screens/`: one file per tab, plus login and checkout.

## Rules to keep

- Money is whole **centavos** (`int`). Show it with `peso()`. Only `unitCost` may have decimals.
- Change saved data through a `CafeStore` method, which must also `_send` the change. Without the `_send` it looks right on screen and is gone after a restart.
- A new kind of change or field touches all of: the store, `shop_data.dart`, `local_db.dart`, `docs/api.md` and the tests.
- Tablets hold real records. New JSON fields need a default when missing, so old databases and backup files still open. A change to the SQLite tables needs a higher `version` and an `onUpgrade`.
- `test/many_days_test.dart` does days of random work and checks that the screen, the saved records and the money agree. A new kind of change belongs in its `work()` too.
- Menu items are never deleted, only marked `removed`, because past sales name them. Order lines keep their own `name`, `isDrink`, prices and size, so editing the menu never changes an old order: show `l.name`, not `l.item.name`.
- Orders are never deleted either. `voidOrder` keeps the order but takes it out of the sales, and out of the vault when cash goes back. Only with an owner's PIN (`ownerWith`), also when a cashier is logged in. In lists use `isOpen`, `isSale` and `isUnpaid`, which leave voided orders out.
- A sale of an earlier day that is not served yet is in both `orders` and `pastSales`. Count sales only through `salesBetween` and `topSellers`.
- Correcting an expense moves the vault total only while its cash move is today's and no cash was counted after it (`changesVault`).
- Show typed amounts with `exact()` and worked-out ones with `qty()`. A form must hand back the old number when its text was not changed. Compare stock with `crumb` to spare, and store it through `tidy()`.
- Availability is per size: ask `canSell`, `sizeToSell` or `servingsLeft`, not only the base size.
- `CafeStore.unsaved` counts changes that may be lost; `Shell` shows them in red on every tab, for everyone.
- Placing an order takes its ingredients from stock, paid or not. Only cash payments go into the vault.
- Opening cash is the total left from the day before, plus what is **added** in Start day (a second move of kind `opening`). Start day never replaces the old cash; only saving a cash count corrects the total. Selling is blocked until then: adding an item, Pay now, Pay later and Take payment go through `ensureDayStarted`, which opens the dialog. Start day asks for one amount; only the count in Vault, for closing, asks for bills and coins (`lib/widgets/vault_cash.dart`), saved as a move of kind `count`. Owners see past days under History (`CafeStore.cashHistory`).
- Only the tab on screen rebuilds when the store changes: `Shell` wraps each tab in a `Cafe` with `active`, and a tab is first built when opened. Use `Cafe.read` where no rebuild is needed. Lists that grow through the day start short with a "Show all".
- `Shell` checks every minute for a new day (`checkDay`), but waits while a dialog is open. An unfinished order is carried over. The same timer locks the tablet when it was left alone (`settings.lockMinutes`, `leftAlone`).
- Drinks and pastries are drawn in `lib/widgets/cup.dart` from the recipe and the ingredient color; there are no picture files. The one picture is the shop's GCash QR (`lib/widgets/gcash_qr.dart`), kept as a record of kind `files`; keep it under 1 MB, since Android cannot read a bigger row.
- Menus, Analytics and Settings are for owners only (`_ownerTabs` in `lib/main.dart`). `_tabs` is indexed by position there, in the badges and in `?tab=`.
- Every add, edit, remove or recorded amount ends with a `toast()` that names it; use `bad: true` when it failed. Ask first before removing something (`confirmRemove`).
- Every screen must fit from 320x568 to 1920x1080, upright and sideways, and with text up to 1.6x larger. `test/widget_test.dart` checks this.
- Tabs are at the side when the screen is 700 wide or a phone is held sideways, else at the bottom. On an upright phone, owners find Menus, Analytics and Settings and Log out under More (`_barTabs` in `lib/main.dart`). Tests open tabs with `openTab` from `test/open_tab.dart`.

## Printing

- Hardware: JK-5802H (58 mm, USB + Bluetooth) with the MC405 cash drawer plugged into the printer. The drawer has no link of its own.
- `lib/printing/escpos.dart` builds the bytes and must say the same as `ReceiptView`. Paper text is plain ASCII: `plain()` drops ₱ and turns ñ into n. Receipts show amounts with `plainPeso()`, on screen too.
- `lib/printing/printer_link.dart` talks to `MainActivity.kt` over Bluetooth serial. Android only; elsewhere `CafeStore.link` is null and nothing prints. USB is not supported.
- The chosen printer is saved on the tablet by the Kotlin side, not in settings or backups.
- A printer problem must never block or undo a sale. Never say something printed unless the send worked. The printer does not report empty paper.
- **Not yet tried on the real printer** (written 2026-12-13). Remove this line once it has been.

## Not real yet

- `Outbox` waits in memory only: with a server, unsent changes are lost if the app closes.
- The server API has no login yet.

## Android release

- App id `com.loveandgrace.cafepos`. Never change it: tablets would see a different app, without the old records. The Kotlin `namespace` is still `com.example.cafe_pos`; that is internal and fine.
- Signed with `android/app/release-key.jks`, password in `android/key.properties`. Both are ignored by git and exist only on the owner's PC and in their backups.
- **Never regenerate, print, commit or upload the key or its password.** If they are missing, the APK comes out unsigned: ask the owner for the backup instead of making a new key.
- For each update, raise `version` in `pubspec.yaml`; the number after `+` must always go up.
- Install over the old app. Uninstalling deletes the records on the tablet, so save a backup first in Settings > Data.

## GitHub

- `https://github.com/RjM091309/posloveandgracecafe`, branch `main`. It was **public** when this was written: no secrets, real PINs, customer data or backup files.
- The repo's own git config uses a GitHub noreply email. Keep it.
- Commit and push only when asked.

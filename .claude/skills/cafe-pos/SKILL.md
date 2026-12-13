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
- Menu items are never deleted, only marked `removed`, because past sales name them.
- Placing an order takes its ingredients from stock, paid or not. Only cash payments go into the vault.
- Menus, Analytics and Settings are for owners only (`_ownerTabs` in `lib/main.dart`). `_tabs` is indexed by position there, in the badges and in `?tab=`.
- Every screen must fit from 360x640 to 1366x768, upright and sideways. `test/widget_test.dart` checks this.

## Printing

- Hardware: JK-5802H (58 mm, USB + Bluetooth) with the MC405 cash drawer plugged into the printer. The drawer has no link of its own.
- `lib/printing/escpos.dart` builds the bytes and must say the same as `ReceiptView`. Paper text is plain ASCII: `plain()` turns ₱ into P and ñ into n.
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

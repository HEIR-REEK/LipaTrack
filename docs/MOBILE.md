# LipaTrack mobile: offline storage

The Flutter app in `mobile/` is a standalone Android app. It does not connect to the web application's FastAPI or PostgreSQL service. Internet permission is not requested by the release manifest; debug/profile builds retain it for Flutter's development tooling.

## Accounts and device data

On first launch, create a business and choose a **username and 6–12 digit PIN**. Usernames are unique on the device, ignoring case. Each local account owns its business; web staff accounts and roles are not synced. Use **More → Change PIN** to change it with the current PIN. A cold start and explicit sign-out require signing in again. There is no email or PIN reset.

- `lipatrack_accounts.sqlite` contains local profiles, salted Argon2id PIN hashes, and persisted cooldowns for repeated incorrect PINs. The PIN itself is not stored.
- `lipatrack_business_<profile ID>.sqlite` is opened on successful sign-in. It holds the customer's contact and activity history, product units and stock ledger, sales and receipt snapshots, credit debts and payments, lending inventory and returns, and in-app notifications. Each profile uses a separate database.
- These files are in Android's app-private storage and excluded from app backup and device transfer. The PIN gates the app; it does not encrypt the database file. Keep the device secured with Android's lock screen.
- Signing out or updating the APK in place keeps local records. There is no sync or backup/restore interface. Uninstalling, clearing app data, or losing the device can permanently remove records. Creating a local account does not copy data from the existing web app; old server data stays on the server.

## Local business rules

SQLite foreign keys enforce links between records. Stock is stored in millionths of the selected stock unit; KSh amounts are in integer cents. Checkout validates prices and unit compatibility, deducts stock, and saves immutable receipt lines and any pay-later balance in one transaction. **Lend money** creates a separate entry in the same money ledger, without a sale or stock change. Payments update the remaining balance in the same transaction. Request keys prevent duplicate checkout, money lending, and payment records. Only good-condition returns replenish available items.

The business database upgrades from v1 to v2 in a transaction the next time the user signs in. The upgrade keeps existing customer records, sales, balances, payment history, loaned items, and alerts. Money lent may have an optional pay-back date. Entries with a date become overdue the day after that date in Nairobi; entries without one use the 30-day overdue rule.

Dashboard and reports read from local records, using Nairobi calendar dates for reporting and overdue status. Low-stock, overdue debt/borrowing, repayment and daily summary alerts are calculated and marked read in the app; there is no background delivery. M-Pesa can be recorded manually for money received outside the app, but STK requests and provider verification are unavailable. The offline app does not send SMS or WhatsApp reminders. The web app and its integrations are unchanged.

## Verify offline

On a development machine with Flutter and the Android SDK:

```sh
cd mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The host tests use SQLite via FFI; on Debian/Ubuntu, install `libsqlite3-dev` if the SQLite shared library is missing. The Android app uses the `sqflite` platform plugin.

For an Android check, start with a fresh install on a test device or emulator and turn on airplane mode. Create an account; add a customer and stock; record a credit sale, then a repayment; lend and return an item. Open the receipt, dashboard, reports and alerts. Close and relaunch the app, sign in with the same username/PIN, then check that all records are still present without a connection.

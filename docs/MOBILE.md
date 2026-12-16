# LipaTrack mobile: offline storage

The Flutter app in `mobile/` is a standalone Android app. It does not connect to the web application's FastAPI or PostgreSQL service. Internet permission is not requested by the release manifest; debug/profile builds retain it for Flutter's development tooling.

## Accounts and device data

On first launch, create a business and choose a **username and four-digit PIN**. Only one local account can be created on a device. After setup, the saved username and business name appear on the login screen and the PIN alone signs in. You may enable fingerprint/face sign-in under **More** after confirming the app PIN and completing Android's biometric prompt; the app PIN remains a fallback. PIN failures have a persisted, progressively increasing cooldown. Use **More → Change PIN** to rotate the PIN; changing it disables biometric sign-in until re-enabled. There is no email or PIN reset.

- `lipatrack_accounts.sqlite` contains local profiles, salted Argon2id PIN hashes, and persisted cooldowns for repeated incorrect PINs. The PIN itself is not stored.
- `lipatrack_business_<profile ID>.sqlite` is opened on successful sign-in. It holds the customer's contact and activity history, product units and stock ledger, sales and receipt snapshots, credit debts and payments, lending inventory and returns, and in-app notifications. Each profile uses a separate database.
- These files are in Android's app-private storage and excluded from app backup and device transfer. The PIN gates the app; it does not encrypt the database file. Keep the device secured with Android's lock screen.
- Adding a customer can open Android's system phone-contact picker. LipaTrack receives only the chosen contact's name and phone number; it does not request broad address-book permission.
- Signing out or updating the APK in place keeps local records. There is no sync or backup/restore interface. Uninstalling, clearing app data, or losing the device can permanently remove records. Creating a local account does not copy data from the existing web app; old server data stays on the server.

## Local business rules

SQLite foreign keys enforce links between records. Stock and lending quantities are stored in millionths of their selected units; KSh amounts are in integer cents. A lending item has a measurement label and value per unit; its total estimated value is calculated from the quantity and is not a borrower charge. Each borrowing keeps a snapshot of the value and unit, and partial returns accept fractional quantities in that same unit. Checkout validates prices and unit compatibility, deducts stock, and saves immutable receipt lines and any pay-later balance in one transaction. **Lend money** creates a separate entry in the same money ledger, without a sale or stock change. Payments update the remaining balance in the same transaction. Request keys prevent duplicate checkout, money lending, and payment records. Only good-condition returns replenish available items.

The business database upgrades from v1/v2 to v3 in a transaction the next time the user signs in. The upgrade keeps existing customer records, sales, balances, payment history, loaned items, and alerts, converting existing whole-item quantities to the new fixed-unit representation. Legacy lending items default to the unit “item” and zero estimated value. Money lent may have an optional pay-back date. Entries with a date become overdue the day after that date in Nairobi; entries without one use the 30-day overdue rule.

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

For an Android check, start with a fresh install on a test device or emulator and turn on airplane mode. Create an account; add a customer from the phone contact picker and stock; record a credit sale, then a repayment; lend and return a fractional quantity in a named unit. Open the receipt, dashboard, reports and alerts. Close and relaunch the app, sign in with the PIN (and test biometric sign-in if enabled), then check that all records are still present without a connection.

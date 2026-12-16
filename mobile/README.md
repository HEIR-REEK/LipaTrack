# LipaTrack mobile

The Flutter Android app works without internet, FastAPI, or PostgreSQL. SQLite on the device is the source of truth for sign-in and business records.

## Run or build

With Flutter and the Android SDK installed:

```sh
cd mobile  # From the repository root
flutter pub get
flutter run
# Or build an installable APK
flutter build apk --release
```

No API URL or server configuration is needed. For development, `flutter analyze` and `flutter test` run from this directory. The SQLite tests use the system SQLite library on Linux (`libsqlite3-dev` on Debian/Ubuntu).

## Using the app

- Create the one local account on this device with a business name, a username and a four-digit PIN. On later sign-ins, the saved username and business name are shown and only the PIN is needed. Enable optional fingerprint/face sign-in in **More** after confirming the app PIN; the PIN always remains available. Repeated incorrect PINs trigger a persisted cooldown.
- When adding a customer, choose a phone contact to copy its name and number. Android presents its own contact picker; LipaTrack only receives the contact you select, not access to the full address book.
- Lending items support fractional quantities in a named measurement unit (up to six decimal places), a KSh value per unit, and a calculated total value. Values are estimates of property, not rental charges. Lent and returned amounts use the item's saved unit.
- From **Home**, add a customer, lend something, lend money, or record a payment or return. See what is still out, who owes you, and what is overdue.
- **Lend money** records cash already given out. It does not create a sale, change stock, or send funds. **Sell with payment later** is for items sold now that the customer will pay for later.
- Sales, receipts, stock, customer history, and reports are still available under **Add** or **More**. Everything is stored on the device.
- Record M-Pesa payments you've received separately as manual, unverified entries. The offline app does not send M-Pesa payment requests, SMS, or WhatsApp messages.

**Records stay on this device.** There is no cloud sync, automatic backup, PIN reset, or import from the web app. Existing web accounts and records are unchanged, but do not appear in the mobile app. Signing out keeps your records; uninstalling or clearing app data removes them.

See [Mobile architecture and verification](../docs/MOBILE.md) for storage and offline testing details.

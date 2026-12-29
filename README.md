# ShopKhata

**Flutter** • **Dart ^3.14.0** • **Android** • [**Latest Release: v1.0.0**](https://github.com/shivaasingh2010-collab/shopkhata/releases/tag/v1.0.0)

**ShopKhata** is an offline-first Android Udhar (credit ledger) app built with Flutter. It helps local shopkeepers track customer credit and payments reliably without requiring an internet connection, cloud account, or subscription.

---

## Key Features

- **Local SQLite Ledger with Running Balances** — Stores customers, transactions, and shop profile locally using `sqflite` with automatic chronological running-balance calculation.
- **Dashboard Summaries** — Clean overview of receivable balances, customer accounts, and ledger activity.
- **Customer Credit Limits** — Set and monitor credit limits per customer to keep track of outstanding dues.
- **Bill Photo Attachments** — Capture or attach receipt/bill photos to ledger entries via `image_picker`.
- **Bilingual English / Hindi WhatsApp Reminders** — Send payment reminders directly on WhatsApp in both English and Hindi with Indian phone number normalization.
- **UPI QR & Deep Links** — Generate scannable UPI QR codes (`qr_flutter`) and launch UPI payment deep links (`url_launcher`) for instant settlement.
- **Printable A4 PDF Statements** — Export and share formatted A4 account statements (`pdf`, `printing`, `share_plus`) using embedded Roboto fonts.
- **Biometric App Lock** — Protect shop financial data with device biometric / passcode authentication (`local_auth`) and automatic locking after 2 minutes in the background.
- **Local JSON Backup & Restore** — Back up and restore ledger data locally in JSON format.
- **Contacts Import** — Quickly add customers directly from the device phonebook using `flutter_contacts`.
- **System Light / Dark Theme** — Adapts seamlessly to system light and dark appearance settings.

---

## Android Download & Installation

Visit the latest GitHub release to review release notes and download the app:

**[Download ShopKhata v1.0.0 Release](https://github.com/shivaasingh2010-collab/shopkhata/releases/tag/v1.0.0)**

To install from a release APK (or a locally built APK):
1. Download or copy the release `.apk` to your Android device.
2. Allow **Install unknown apps** for your browser or file manager if prompted.
3. Open the APK file to install ShopKhata.

> **Note:** If no pre-built APK asset is attached to the release yet, you can build one directly from source using `flutter build apk --release` below.

---

## Tech Stack

| Category | Packages / Tools |
| :--- | :--- |
| **Framework & Language** | Flutter, Dart (`^3.14.0`), `material_ui` |
| **State Management** | `provider` (`^6.1.6`) |
| **Local Database** | `sqflite` (`^2.4.8`), `path` (`^1.9.1`) |
| **Formatting & Utilities** | `intl` (`^0.20.3`), `cupertino_icons` (`^1.0.8`) |
| **Contacts & Communication** | `flutter_contacts` (`^2.6.4`), `url_launcher` (`^6.3.3`) |
| **Payments & QR** | `qr_flutter` (`^4.1.0`) |
| **Media & Documents** | `image_picker` (`^1.2.4`), `pdf` (`^3.14.0`), `printing` (`^6.0.0`), `share_plus` (`^13.3.1`) |
| **Security** | `local_auth` (`^3.0.4`) |
| **Testing & Linting** | `flutter_test`, `sqflite_common_ffi` (`^2.4.8`), `flutter_lints` (`^6.0.0`) |

---

## Project Structure

```text
shopkhata/
├── android/                        # Android platform configuration
├── assets/
│   └── fonts/                      # Embedded Roboto fonts for A4 PDF statements
├── lib/
│   ├── main.dart                   # App entry point & provider wiring
│   ├── models/
│   │   ├── customer.dart           # Customer model & credit limit data
│   │   ├── ledger_transaction.dart # Credit/payment transaction model
│   │   └── shop_profile.dart       # Shop metadata & UPI configuration
│   ├── providers/
│   │   └── ledger_provider.dart    # State management & ledger operations
│   ├── screens/
│   │   ├── customer_ledger_screen.dart
│   │   ├── dashboard_screen.dart
│   │   ├── lock_screen.dart
│   │   ├── onboarding_screen.dart
│   │   └── settings_screen.dart
│   ├── services/
│   │   ├── database_service.dart      # SQLite schema, CRUD & running balances
│   │   ├── pdf_statement_service.dart # A4 PDF statement generation & sharing
│   │   └── whatsapp_upi_service.dart  # Bilingual WhatsApp reminders & UPI links
│   ├── utils/
│   │   ├── app_theme.dart          # Light/Dark Material theme definitions
│   │   └── formatters.dart         # Currency & phone number formatters
│   └── widgets/
│       ├── add_transaction_sheet.dart # Modal sheet for adding entries
│       └── upi_qr_sheet.dart          # UPI QR code bottom sheet
├── test/
│   └── database_service_test.dart  # SQLite service unit tests
└── pubspec.yaml                    # Dependencies & asset configuration
```

---

## Local Development & Build

### Prerequisites
- Flutter SDK compatible with Dart `^3.14.0`
- Android SDK / Android Studio (or a connected Android device)

### Commands

```bash
# Install dependencies
flutter pub get

# Run the app on a connected device or emulator
flutter run

# Run tests
flutter test

# Build a release APK
flutter build apk --release
```

The compiled release APK will be generated at `build/app/outputs/flutter-apk/app-release.apk`.

# MoneyTracker — Privacy-First Offline Personal Finance Tracker for iOS

**MoneyTracker** is a native, security-hardened iOS 17+ personal finance application built purely with **SwiftUI**, **SwiftData**, **Swift Charts**, **CryptoKit**, and **LocalAuthentication** — with **zero third-party dependencies**, **zero analytics or telemetry**, and **100% offline-first on-device storage**.

Every financial calculation runs through an exact `Decimal`-only arithmetic pipeline, while storage, authentication, UI snapshotting, and data imports/exports are engineered to align with **OWASP MASVS (Mobile Application Security Verification Standard)** controls.

---

## 1. Project Overview & Enhanced Feature Set

### Core 10 Capabilities
1. **Executive Financial Dashboard** — Live derived total balance (scoped to the active currency), monthly income vs. expense summary cards, category expense **Donut Chart** (`Swift Charts`), financial health snapshot, and recent transactions feed.
2. **Fast Transaction Management & Quick-Add** — Floating Quick-Add action button across primary tabs for recording income and expenses with strict locale-aware `Decimal` validation, sanitized notes, account selection, and category assignment.
3. **Multi-Account & Multi-Currency Catalog** — Manage `Bank`, `Cash`, and `E-Wallet` accounts across ISO 4217 currencies (defaulting to `IDR`, supporting 0-decimal and 2-decimal currencies without cross-currency mixing or implicit FX assumptions). Accounts with history are archived rather than destructively deleted.
4. **Default & Custom Categories** — Pre-seeded localized income and expense categories with SF Symbols and validated hex colors, plus user-created custom categories with automatic `"Other"` fallback reassignment on deletion.
5. **Monthly Category Budgets & Threshold Alerts** — Per-category monthly spending limits with real-time progress bars (`Safe`, `Warning ≥ 80%`, `Exceeded ≥ 100%`) and state-machine-driven local notifications (`UNUserNotificationCenter`) that fire once per threshold crossing.
6. **Drift-Free Recurring Rules** — Automated `Daily`, `Weekly`, and `Monthly` income/expense templates that catch up idempotently whenever the app enters the foreground while `NSFileProtectionComplete` unlocks the store.
7. **Multi-Criteria Search & Filtering** — Instant filtering across date ranges, transaction types (including transfers), accounts, categories, and full-text note/category search (`FilterSheet`).
8. **Interactive Financial Reports** — Period navigation (`Week`, `Month`, `Year`, `Custom`) featuring income vs. expense **Trend Bar Charts** and ranked **Category Breakdowns**.
9. **Biometric & In-App Passcode App Lock** — Dedicated 6-digit in-app passcode (salted PBKDF2-HMAC-SHA256) paired with Face ID / Touch ID (`deviceOwnerAuthenticationWithBiometrics`), monotonic auto-lock timer, and app-switcher privacy blur.
10. **Strict RFC 4180 CSV Import & Export** — Two-pass validated, all-or-nothing transactional CSV import with formula-injection neutralization and multiset duplicate skipping.

### Enhanced Financial & Security Features
- **Atomic Account-to-Account Transfers (`TransferService`)** — Moves funds between same-currency accounts as two paired `MoneyTransaction` legs sharing a single `transferPairID` (outgoing `.expense` + incoming `.income`). Account balances update naturally, while income/expense totals, trend charts, and category budgets automatically exclude transfer legs. Deleting either leg deletes both legs atomically in one transaction.
- **Personal Savings Goals (`SavingsGoal`)** — Track dedicated targets (e.g., Emergency Fund, Travel, Hardware) with `Decimal` target and saved amounts, optional target dates, custom SF Symbols/colors, floored percentage completion (so `99.9%` never prematurely displays `100%`), and dynamically computed suggested monthly contributions.
- **Financial Velocity & Runway Insights (`InsightsService`)** — Pure offline `Decimal` intelligence cards displaying:
  - **30-Day Normalized Recurring Commitment** across active daily, weekly (`× 13 / 3`), and monthly expense rules.
  - **Pro-Rated Spending Pace (%)** comparing month-to-date spending against the elapsed share of the prior month.
  - **Emergency Runway (Months)** derived from total active liquid balance divided by trailing 3-month average monthly expenses.
  - **Highest-Spending Weekday & Single Largest Expense** within the selected reporting window.
- **Offline PDF Financial Statements (`PDFReportService`)** — Renders clean, printable A4 statements completely on-device in memory using `UIGraphicsPDFRenderer` (executive summary box, active account balances, and up to 500 recent transactions) directly into `NSFileProtectionComplete` temporary storage.
- **AES-256-GCM `.mtenc` Encrypted Exports (`SecureExportService`)** — Protects exported CSV archives with a user passphrase (`≥ 8` characters) using **PBKDF2-HMAC-SHA256 (310,000 iterations)** and **AES-256-GCM** with an authenticated `"MTENC1" ‖ 16-byte salt` header (AAD), plus full round-trip `.mtenc` decryption on import.
- **Privacy-Preserving Email Export (`MailComposeView`)** — Wraps `MFMailComposeViewController` to email `.mtenc`, `.csv`, or `.pdf` attachments while strictly omitting balances, totals, account names, and pre-filled recipients from the email subject and body.
- **Runtime Security Posture Audit & Emergency Data Wipe (`SecurityAuditService`)** — Live 7-point OWASP MASVS posture inspector inside `SecuritySettingsView` (checking OS device passcode, in-app passcode lock, biometric enrollment, `NSFileProtectionComplete`, `NSURLIsExcludedFromBackupKey` unencrypted backup exclusion, live `UIScreen.isCaptured` screen-capture shield, and offline vs. iCloud network posture) paired with a passcode-gated **Emergency Wipe** that deletes all financial records, rules, budgets, savings goals, notifications, and temporary files before cleanly re-seeding defaults.

### Personalized Experience for William (`Personalization` & `PersonalizationView`)
- **Owner Profile, Monogram & Time-of-Day Greetings** — Pre-configured for **William** (`Personalization.defaultOwnerName = "William"`, bundle ID `com.william.MoneyTracker`) with a dynamic 2-letter monogram badge (`Personalization.initials(for:)`) and localized morning, afternoon, and evening greetings (`Personalization.greeting(ownerName:now:calendar:)`) in English and Bahasa Indonesia. The display name is editable at any time in **Settings → Personalization**, sanitized via `InputValidator`, and persisted in the hardware-backed Keychain.
- **Curated Accent Themes (`AppTheme`)** — Switch live across 5 tailored color palettes stored in Keychain: **Emerald** (`#16A34A`, default), **Ocean** (`#0284C7`), **Indigo** (`#4F46E5`), **Amber** (`#D97706`), and **Rose** (`#E11D48`).
- **1-Tap Stealth Balance Masking + `.privacySensitive()`** — Instant anti-shoulder-surfing toggle (`SettingsStore.areBalancesHidden` & `Personalization.displayAmount`) that masks live balances and totals as `"IDR ••••••"`, paired with SwiftUI `.privacySensitive()` redaction during system transitions and captures.
- **One-Tap Indonesian Wallet & Bank Presets** — Quick-add account presets (`Personalization.walletPresets`) for **BCA**, **Mandiri**, **Bank Jago**, **GoPay**, **OVO**, and **DANA** (`IDR`) for frictionless local setup.

---

## 2. Complete Folder Tree

Every file in the repository is organized by architectural responsibility:

```text
Personal Money Tracker/
├── .github/
│   └── workflows/
│       └── build-ipa.yml
├── project.yml
├── README.md
└── MoneyTracker/
    ├── Info.plist
    ├── MoneyTracker.entitlements
    ├── MoneyTrackerApp.swift
    ├── PrivacyInfo.xcprivacy
    ├── App/
    │   ├── AppEnvironment.swift
    │   ├── PersistenceController.swift
    │   └── RootView.swift
    ├── Models/
    │   ├── Account.swift
    │   ├── Budget.swift
    │   ├── Category.swift
    │   ├── DefaultData.swift
    │   ├── Enums.swift
    │   ├── MoneyTransaction.swift
    │   ├── RecurringRule.swift
    │   └── SavingsGoal.swift
    ├── Services/
    │   ├── AuthService.swift
    │   ├── BalanceService.swift
    │   ├── BudgetService.swift
    │   ├── CSVService.swift
    │   ├── InsightsService.swift
    │   ├── KeychainService.swift
    │   ├── NotificationService.swift
    │   ├── PDFReportService.swift
    │   ├── RecurringService.swift
    │   ├── SecureExportService.swift
    │   ├── SecurityAuditService.swift
    │   ├── SettingsStore.swift
    │   └── TransferService.swift
    ├── Utilities/
    │   ├── AppLogger.swift
    │   ├── Crypto.swift
    │   ├── CurrencyFormatter.swift
    │   ├── DateRange.swift
    │   ├── ErrorMessage.swift
    │   ├── Haptics.swift
    │   ├── InputValidator.swift
    │   └── Personalization.swift
    ├── ViewModels/
    │   ├── BudgetViewModel.swift
    │   ├── CatalogViewModel.swift
    │   ├── ChartModels.swift
    │   ├── DashboardViewModel.swift
    │   ├── DataExchangeViewModel.swift
    │   ├── RecurringViewModel.swift
    │   ├── ReportsViewModel.swift
    │   ├── SavingsGoalViewModel.swift
    │   ├── SecuritySettingsViewModel.swift
    │   ├── TransactionFormViewModel.swift
    │   ├── TransactionListViewModel.swift
    │   └── TransferFormViewModel.swift
    ├── Views/
    │   ├── Budgets/
    │   │   ├── BudgetFormView.swift
    │   │   ├── BudgetListView.swift
    │   │   ├── SavingsGoalFormView.swift
    │   │   └── SavingsGoalsView.swift
    │   ├── Components/
    │   │   ├── CategoryIcon.swift
    │   │   ├── EmptyStateView.swift
    │   │   ├── ProgressBar.swift
    │   │   └── QuickAddButton.swift
    │   ├── Dashboard/
    │   │   ├── DashboardView.swift
    │   │   ├── DonutChartView.swift
    │   │   └── RecentTransactionsView.swift
    │   ├── Reports/
    │   │   ├── CategoryBreakdownView.swift
    │   │   ├── ReportsView.swift
    │   │   └── TrendBarChart.swift
    │   ├── Security/
    │   │   ├── LockView.swift
    │   │   └── PrivacyBlurModifier.swift
    │   ├── Settings/
    │   │   ├── AccountFormView.swift
    │   │   ├── AccountsView.swift
    │   │   ├── CategoriesView.swift
    │   │   ├── CategoryFormView.swift
    │   │   ├── CurrencyPickerView.swift
    │   │   ├── ImportExportView.swift
    │   │   ├── MailComposeView.swift
    │   │   ├── PersonalizationView.swift
    │   │   ├── RecurringFormView.swift
    │   │   ├── RecurringView.swift
    │   │   ├── SecuritySettingsView.swift
    │   │   └── SettingsView.swift
    │   └── Transactions/
    │       ├── AmountField.swift
    │       ├── FilterSheet.swift
    │       ├── TransactionFormView.swift
    │       ├── TransactionListView.swift
    │       └── TransferFormView.swift
    ├── iCloudSync/
    │   ├── CloudSyncConfiguration.swift
    │   └── CloudSyncSettingsView.swift
    ├── Preview/
    │   └── SampleData.swift
    ├── Resources/
    │   ├── Localizable.xcstrings
    │   └── Assets.xcassets/
    │       ├── Contents.json
    │       ├── AccentColor.colorset/
    │       │   └── Contents.json
    │       └── AppIcon.appiconset/
    │           └── Contents.json
    └── MoneyTrackerTests/
        ├── AuthAndKeychainTests.swift
        ├── BudgetServiceTests.swift
        ├── CSVServiceTests.swift
        ├── CurrencyFormatterTests.swift
        ├── RecurringServiceTests.swift
        ├── SecureExportServiceTests.swift
        └── TransferAndInsightsTests.swift
```

---

## 3. Architecture & Data Integrity Design

### MVVM + `@Observable` + Protocol-Backed Testable Services
- **State & Dependency Injection**: `AppEnvironment` (`@MainActor @Observable`) composes `SettingsStore`, `AuthService`, and `NotificationService` at app startup and injects them through the SwiftUI environment alongside the SwiftData `ModelContainer`.
- **Protocol-Backed Secure Persistence**: `SettingsStore` depends on the `SecureStore` protocol rather than concrete Keychain APIs:
  - Production uses `KeychainStore` (hardware-backed iOS Keychain).
  - Unit tests and `#Preview` containers inject `InMemorySecureStore` alongside `PersistenceController.makeContainer(inMemory: true)` for deterministic, side-effect-free testing.
- **Stateless Domain Services**: Pure calculation engines (`BalanceService`, `BudgetService`, `InsightsService`, `CSVService`, `TransferService`, `RecurringService`, `SecureExportService`) are decoupled from SwiftUI views so every invariant is directly verifiable under XCTest.

### `Decimal`-Only Money Pipeline (Zero `Double` Drift)
- **No Binary Floating-Point Money**: Every model attribute (`MoneyTransaction.amount`, `Account.openingBalance`, `Budget.limit`, `RecurringRule.amount`, `SavingsGoal.targetAmount` / `savedAmount`) and every intermediate sum uses `Foundation.Decimal`. `Double` is restricted exclusively to UI-only clamped `0...1` progress bar fractions and `Swift Charts` plotting coordinates.
- **Deterministic Minor-Unit Precision**: `CurrencyFormatter` enforces an explicit currency fraction-digit table (`0` fraction digits for `IDR`, `JPY`, `KRW`, `VND`, `CLP`, `ISK`, `UGX`, `XAF`, `XOF`, `XPF`, `PYG`, `RWF`; `2` fraction digits for standard decimal currencies such as `USD`, `EUR`, `GBP`, `SGD`) with half-away-from-zero (`NSDecimalRound(..., .plain)`) rounding.
- **Locale-Safe Parsing & `en_US_POSIX` Serialization**: User input accepts locale-specific grouping and decimal separators while rejecting ambiguous input (letters, multiple decimal separators, scientific notation). Canonical CSV amounts and `yyyy-MM-dd` dates always serialize and deserialize with `Locale(identifier: "en_US_POSIX")`.
- **Exact Threshold Comparisons**: Budget warning thresholds use exact integer-scaled decimal comparisons (`spent * 10 >= limit * 8` for `≥ 80%`) and downward rounding (`NSDecimalRound(..., .down)`) for displayed percentages so `79.9%` never triggers or displays as `80%`.

### Referential & Temporal Integrity Invariants
- **Derived Balances (`BalanceService`)**: Account balances are **never stored as mutable columns** that could drift out of sync. Every balance is computed on demand as:
  $$\text{Balance}(\text{account}) = \text{openingBalance} + \sum \text{income} - \sum \text{expense}$$
  Multi-account totals filter strictly by `!isArchived && currencyCode == activeCurrency`.
- **Atomic Dual-Leg Transfers (`TransferService`)**: Creating a transfer validates that source and destination accounts are distinct and share the same `currencyCode`, then inserts both legs sharing a `UUID` (`transferPairID`) in a single `context.save()`. `BalanceService.totals(...)`, `BalanceService.expenseBreakdown(...)`, `BudgetService.spent(...)`, and `InsightsService` check `!tx.isTransfer` so moving money between accounts never distorts spending analytics. `TransferService.deleteTransactionOrPair(_:in:)` fetches all siblings matching `transferPairID` and deletes them atomically.
- **Drift-Free Recurring Catch-Up (`RecurringRule` & `RecurringService`)**: Each occurrence date is anchored directly to the rule's origin via `calendar.date(byAdding: frequency.calendarComponent, value: index, to: startDate)` (`startDate + n × frequency`) rather than adding to the previous occurrence. A monthly rule starting on January 31 lands on February 28/29 and returns to March 31 without permanent day-of-month drift. `RecurringService.generateDue` skips days already posted for that `recurringRuleID` (idempotency guard) and caps catch-up at `maxPerRun = 1_000` iterations per run.
- **Catalog Delete & Fallback Rules (`CatalogViewModel`)**:
  - Accounts have `@Relationship(deleteRule: .deny)` and cannot be deleted once transactions or recurring rules reference them (they are archived instead, and their currency code becomes immutable once history exists).
  - Built-in default categories cannot be deleted. Deleting a custom category first reassigns all of its transactions and recurring rules to the built-in `"Other"` fallback category (`Category.fallbackKey(for: kind)`) and cascades deletion only to its category-specific budgets.

---

## 4. Security & Privacy Architecture (OWASP MASVS Alignment)

| MASVS Domain | Control Implemented in MoneyTracker | Key Files |
| :--- | :--- | :--- |
| **MASVS-STORAGE** | `NSFileProtectionComplete` on database & temp exports; `NSURLIsExcludedFromBackupKey` device-backup exclusion; Keychain (`WhenPasscodeSetThisDeviceOnly`) instead of `UserDefaults`; redacted `os.Logger`. | `PersistenceController.swift`, `KeychainService.swift`, `MoneyTracker.entitlements`, `AppLogger.swift` |
| **MASVS-AUTH** | Biometrics via `.deviceOwnerAuthenticationWithBiometrics` + `evaluatedPolicyDomainState` check; 6-digit passcode via PBKDF2-HMAC-SHA256 (210k iterations, enforced parameter guards), constant-time equality, persisted exponential lockout, monotonic auto-lock, custom keypad. | `AuthService.swift`, `Crypto.swift`, `LockView.swift` |
| **MASVS-PLATFORM** | Full view-hierarchy removal while locked; `PrivacyBlurModifier` on non-active `ScenePhase` and live `UIScreen.isCaptured` Screen Recording / AirPlay Mirroring shield; 1-tap Stealth Balance Masking + `.privacySensitive()`; privacy-clean `MFMailComposeViewController`. | `RootView.swift`, `PrivacyBlurModifier.swift`, `Personalization.swift`, `MailComposeView.swift` |
| **MASVS-CRYPTO & CODE** | Hardened CSPRNG & PBKDF2 guards (`salt` non-empty, `≥ 100k` iterations, `≥ 16B` key); AES-256-GCM `.mtenc` exports (PBKDF2 310k iterations + AAD header); RFC 4180 CSV parser with 5 MB / 20k-row bounds, lossless formula-injection bijection, and atomic rollback. | `Crypto.swift`, `SecureExportService.swift`, `CSVService.swift`, `InputValidator.swift` |
| **MASVS-PRIVACY & NETWORK** | 100% offline-first default (`CloudKitDatabase.none`), zero analytics/SDKs, `PrivacyInfo.xcprivacy`, opt-in isolated `iCloudSync` module, 7-point runtime posture audit & emergency wipe. | `PrivacyInfo.xcprivacy`, `CloudSyncConfiguration.swift`, `SecurityAuditService.swift` |

### Detailed Security Controls (7-Point Runtime Posture + Crypto & Data Guards)

#### 1. Encrypted Storage at Rest & Unencrypted Backup Exclusion (`MASVS-STORAGE`)
- **Application Support Isolation & Complete File Protection**: `PersistenceController` places `MoneyTracker.store` inside `Application Support/MoneyTracker/` (never `Documents/`, preventing exposure via the iOS Files app or iTunes file sharing) and applies `FileProtectionType.complete` (`NSFileProtectionComplete`) to both the directory and SQLite's `.store`, `-wal`, and `-shm` files—backed globally by `MoneyTracker.entitlements`. Keys are evicted from memory shortly after the device locks.
- **Device Backup Exclusion (`NSURLIsExcludedFromBackupKey`)**: `PersistenceController.excludeFromDeviceBackups(_:)` sets `URLResourceValues.isExcludedFromBackup = true` on the `Application Support/MoneyTracker/` directory so unencrypted Finder, iTunes, Windows Apple Devices, or iCloud full-device backups cannot silently extract the raw SQLite ledger. `PersistenceController.isStoreExcludedFromBackup()` verifies this flag live on disk for `SecurityAuditService`.
- **Zero `UserDefaults` Footprint**: Preferences, owner profile name, theme, stealth-mask state, screen-capture shield flag, currency selection, lock flags, failed-attempt counters, lockout timestamps, biometric domain-state digests, and salted passcode hashes are stored exclusively in `KeychainStore` using `kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly` (never included in backups, never migrated to new devices). If a user runs on a device without an OS passcode, `KeychainStore` falls back to device-bound `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and `SecurityAuditService` surfaces a prominent warning in Security Settings.
- **Ephemeral Protected Exports**: Exported `.mtenc`, `.csv`, and `.pdf` files are written to `tmp/Exports/` with `[.atomic, .completeFileProtection]` and wiped via `SecureExportService.cleanUp()` on app launch, upon share/mail sheet dismissal, when entering `.background`, and whenever the app locks.

#### 2. Biometric, Passcode Authentication & PBKDF2 Parameter Guards (`MASVS-AUTH` & `MASVS-CRYPTO`)
- **Strict Biometric Policy & Re-Enrolment Detection**: `AuthService` evaluates `LAPolicy.deviceOwnerAuthenticationWithBiometrics` exclusively — never `.deviceOwnerAuthentication` — so an attacker who shoulder-surfed the iOS device passcode cannot use it to bypass MoneyTracker's own lock. When biometrics are enabled, `AuthService` records `context.evaluatedPolicyDomainState` (hashed) and automatically revokes biometric unlock if a new face or fingerprint is enrolled in iOS Settings, forcing in-app passcode re-verification.
- **Hardened In-App 6-Digit Passcode & Primitive Guards**:
  - **Enforced Crypto Parameter Floors (`Crypto.swift`)**: `Crypto.randomBytes(_:)` rejects non-positive byte counts (`count <= 0`) with `CryptoError.randomFailed`, and `Crypto.pbkdf2` rejects empty salts, `< 100,000` iterations, or `< 16`-byte derived key lengths with `CryptoError.derivationFailed` so weak parameters can never be called accidentally.
  - **Key Stretching**: Salted with 16 CSPRNG bytes (`SecRandomCopyBytes`) and hashed via **PBKDF2-HMAC-SHA256 (`210,000` iterations)** (`CommonCrypto`).
  - **Side-Channel Resistance**: Verified with constant-time byte comparison (`Crypto.constantTimeEqual`).
  - **Brute-Force Throttling**: After `5` failed attempts, `AuthService` enforces an exponentially growing lockout (`30s`, `60s`, `120s`, … capped at `3,600s` / 1 hour) persisted in the Keychain so force-quitting and relaunching the app never resets the timer.
  - **Tamper-Proof Auto-Lock**: Background elapsed time is measured with `CLOCK_MONOTONIC_RAW` (`Crypto.monotonicSeconds()`), rendering system wall-clock rollbacks ineffective.
  - **Custom Keypad (`LockView`)**: Digit entry uses a dedicated SwiftUI keypad grid rather than a system `TextField`, preventing the passcode from touching the iOS keyboard cache, predictive text, or clipboard.

#### 3. Screen Capture Shield, Stealth Balance Masking & Snapshot Protection (`MASVS-PLATFORM`)
- **View Hierarchy Eviction When Locked**: In `RootView`, when `environment.auth.isLocked` is `true`, the entire `TabView` is removed from the SwiftUI hierarchy (not merely covered by an overlay). Any open modal sheet is automatically dismissed, and VoiceOver or accessibility hierarchy inspection cannot read financial views underneath.
- **Pre-Snapshot Blur (`PrivacyBlurModifier`)**: Whenever `scenePhase != .active` (entering the app switcher, pulling down Notification Center / Control Center, or receiving a phone call), `RootView` immediately applies a `30pt` Gaussian blur plus an opaque `.regularMaterial` shield overlay before iOS captures the multitasking snapshot.
- **Live Screen Recording & AirPlay Mirroring Shield (`UIScreen.isCaptured`)**: When `SettingsStore.blockScreenCapture` is active (enabled by default), `PrivacyBlurModifier` monitors `UIScreen.main.isCaptured` and `UIScreen.capturedDidChangeNotification` in real time—immediately obscuring the entire UI with a `30pt` blur, `.regularMaterial` cover, and warning banner whenever iOS Screen Recording, AirPlay Mirroring, or QuickTime screen capture is active.
- **1-Tap Stealth Balance Masking + `.privacySensitive()`**: Users can hide all currency figures in public with a single tap (`SettingsStore.areBalancesHidden`, replacing exact amounts with `"IDR ••••••"` via `Personalization.displayAmount`), while monetary views carry SwiftUI's `.privacySensitive()` modifier so system widgets, lock-screen surfaces, and OS captures automatically redact financial values.

#### 4. Safe Data Exchange & Authenticated Encryption (`MASVS-CRYPTO` & `MASVS-CODE`)
- **RFC 4180 CSV Hardening (`CSVService`)**:
  - **Resource Bounds**: Rejects files over **5 MB** (`5,000,000` bytes), **20,000 rows**, or **100 newly created accounts/categories** to prevent memory exhaustion and database flooding.
  - **Lossless Formula-Injection Bijection**: On export, any field starting with `=`, `+`, `-`, `@`, `\t`, `\r` (or one or more `'` characters immediately preceding a trigger) is prefixed with `'`, neutralizing spreadsheet DDE/formula execution in Excel, Numbers, and Google Sheets. On import, `unescapeFormulaGuard` strips that single guard apostrophe so `export → import` round-trips every string losslessly.
  - **Two-Pass All-or-Nothing Transactional Commit**: Pass 1 (`parse`) validates every cell through `InputValidator` (reporting only line numbers, never echoing potentially malicious file content in error banners). Pass 2 (`commit`) inserts records and saves in a single transaction, calling `context.rollback()` on any error.
  - **Multiset Idempotent Duplicate Detection**: Re-importing the same file skips rows already present in the store while preserving legitimate same-day identical transactions within a single file.
- **AES-256-GCM `.mtenc` Format (`SecureExportService`)**:
  - Binary layout: `"MTENC1"` (6-byte magic) `‖` `salt` (16 random bytes) `‖` `AES.GCM.SealedBox.combined` (12-byte nonce `‖` ciphertext `‖` 16-byte authentication tag).
  - Key derivation: **PBKDF2-HMAC-SHA256** with **310,000 iterations** (32-byte symmetric key).
  - Header authentication: `"MTENC1" ‖ salt` is bound as **Associated Authenticated Data (AAD)**, so any header tampering fails GCM tag verification with a single uniform error (`ExportError.wrongPassphraseOrCorrupt`).
- **Unencrypted Export Guardrails**: Attempting to email or share an unencrypted `.csv` or `.pdf` triggers an explicit destructive confirmation dialog warning that plaintext financial records are readable by mail servers and cloud storage providers.

#### 5. Zero-Telemetry Privacy & Isolated Cloud Module (`MASVS-PRIVACY` & `MASVS-NETWORK`)
- **100% Offline Default**: No `URLSession` calls, no web views, no third-party packages, and `ITSAppUsesNonExemptEncryption = false` in `Info.plist` (uses standard OS CryptoKit/CommonCrypto exemptions).
- **App Store Privacy Manifest (`PrivacyInfo.xcprivacy`)**: Declares `NSPrivacyTracking = false`, empty `NSPrivacyTrackingDomains`, empty `NSPrivacyCollectedDataTypes`, and `NSPrivacyAccessedAPICategoryFileTimestamp` (`C617.1`). Because `UserDefaults` is never touched, `NSPrivacyAccessedAPICategoryUserDefaults` is not required.
- **Isolated `iCloudSync` Module**: All CloudKit code is quarantined inside `MoneyTracker/iCloudSync/`. Unless the user explicitly opts in and the developer enables CloudKit entitlements, `CloudSyncConfiguration.database(enabled: false)` passes `.none` to SwiftData's `ModelConfiguration`.
- **7-Point Runtime Security Audit (`SecurityAuditService`)**: Evaluates `devicePasscode`, `appLock`, `biometrics` (when biometric hardware is present), `fileProtection`, `backupExclusion`, `screenCaptureShield`, and `networkPosture` in real time inside `SecuritySettingsView`, paired with a passcode-confirmed **Emergency Data Wipe**.

---

## 5. Installing on Your Physical iPhone from Windows (No Mac Required)

Because Apple's iOS compiler (`xcodebuild`) only runs on macOS, this project includes an automated GitHub Actions macOS build pipeline (`.github/workflows/build-ipa.yml`) that compiles the app, runs all **7 XCTest security & math suites** on an iOS 17 Simulator, and packages **`MoneyTracker-William.ipa`** ready for direct USB sideloading from **Windows** using a **free personal Apple ID** — **no Mac and no paid Apple Developer subscription required**.

### Step 1 — Push This Project to a Private GitHub Repository
1. Create a new **Private** repository on [GitHub](https://github.com/new) (e.g., `Personal-Money-Tracker`). Keeping it **Private** ensures your personal build artifacts remain visible only to you (GitHub provides free macOS Actions minutes on private repositories).
2. Open **PowerShell** in `c:\Users\WILLIAM\Documents\Personal Money Tracker` and push the project:
   ```powershell
   git init
   git branch -M main
   git add .
   git commit -m "Initial commit: MoneyTracker for William"
   git remote add origin https://github.com/<YOUR_GITHUB_USERNAME>/Personal-Money-Tracker.git
   git push -u origin main
   ```

### Step 2 — Run `.github/workflows/build-ipa.yml` & Download `MoneyTracker-William.ipa`
1. Open your GitHub repository in a browser and click the **Actions** tab.
2. Select **Build MoneyTracker iPhone IPA & Run Security Tests** (it triggers automatically on every push to `main`, or you can trigger it manually anytime by clicking **Run workflow**).
3. Wait ~3–5 minutes for the `macos-14` job (`Verify XCTests & Build Unsigned iPhone IPA`) to turn green. Behind the scenes, the workflow:
   - Generates `MoneyTracker.xcodeproj` from `project.yml` (`com.william.MoneyTracker`) via **XcodeGen**.
   - Runs all **7 XCTest suites** on an iPhone 15 iOS 17 Simulator.
   - Builds an unsigned `Release` `iphoneos` binary (omitting the paid-only `com.apple.developer.default-data-protection` provisioning entitlement so a free Apple ID can sign the IPA, while `PersistenceController` still enforces `FileProtectionType.complete` and `isExcludedFromBackup = true` programmatically on disk).
4. Scroll to the **Artifacts** section at the bottom of the completed workflow run, click **`MoneyTracker-William-iPhone-IPA`** to download the `.zip`, and extract **`MoneyTracker-William.ipa`** on your Windows PC.

### Step 3 — Turn On iOS Developer Mode on Your iPhone (iOS 16 / 17+)
Apple requires **Developer Mode** for any sideloaded personal app on iOS 16 and iOS 17+:
1. Note: If the **Developer Mode** row does not appear yet in Settings, complete **Step 4** below first — iOS reveals the toggle as soon as the first sideloaded app is installed on the device.
2. On your iPhone, open **Settings → Privacy & Security → Developer Mode**.
3. Toggle **Developer Mode** **ON** and tap **Restart**.
4. After your iPhone reboots, tap **Turn On** on the prompt and enter your iPhone device passcode.

### Step 4 — Sideload `MoneyTracker-William.ipa` Over USB from Windows

> **Windows Driver Prerequisite**: Install Apple's direct standalone Windows installers for **iTunes** and **iCloud for Windows** (the standard Win32 installers from Apple's website rather than the Microsoft Store versions) so Windows has the Apple Mobile Device USB driver and local Anisette authentication support. Connect your iPhone to your Windows PC via USB cable, unlock the iPhone, and tap **Trust** on the *"Trust This Computer?"* prompt.

#### Option A — Sideloadly (Fastest Direct USB Install)
1. Download and install **[Sideloadly](https://sideloadly.io/)** (64-bit Windows installer) and launch it.
2. Confirm your USB-connected iPhone appears in the **iDevice** dropdown.
3. Click the **IPA** icon (or drag and drop **`MoneyTracker-William.ipa`** into Sideloadly).
4. Enter your **Apple ID email** in the *Apple Account* field and click **Start**.
5. If prompted (first run only), enter your Apple ID password and 6-digit 2FA verification code — Sideloadly communicates directly with Apple's signing servers to issue a free 7-day Personal Team certificate for `com.william.MoneyTracker` and installs the app onto your iPhone.
6. On your iPhone, go to **Settings → General → VPN & Device Management** → under **Developer App**, tap your Apple ID → tap **Trust** → **Trust**. (If you haven't enabled **Developer Mode** in **Step 3** yet, enable it now.)

#### Option B — AltStore (Automatic Wi-Fi 7-Day Refresh)
1. Download **[AltServer for Windows](https://altstore.io/)**, extract and install it, then launch **AltServer** (it appears as a diamond icon in the Windows system tray near the clock).
2. With your iPhone connected via USB, click the **AltServer** tray icon → **Install AltStore → [Your iPhone]**, and sign in with your Apple ID.
3. Once **AltStore** appears on your iPhone, trust your Apple ID in **Settings → General → VPN & Device Management** (and enable **Developer Mode** per **Step 3**).
4. Save **`MoneyTracker-William.ipa`** to **iCloud Drive** (or email/AirDrop/copy it to the **Files** app on your iPhone).
5. Open **AltStore** on your iPhone → **My Apps** tab → tap **`+`** in the top-left corner → select **`MoneyTracker-William.ipa`**.
6. AltStore installs **MoneyTracker** and automatically refreshes its free 7-day Apple signature over Wi-Fi whenever your iPhone is on the same Wi-Fi network as your Windows PC running AltServer!

> **Data Persistence Tip for Free Apple IDs**: Free Apple ID certificates last **7 days**. Re-sideloading `MoneyTracker-William.ipa` with Sideloadly (or refreshing in AltStore) using the **same Apple ID** updates the app in place **without wiping your SwiftData transactions or Keychain settings**. For extra peace of mind, you can also export an AES-256-GCM encrypted `.mtenc` backup anytime from **Settings → Import & Export**.

---

## 6. Step-by-Step Xcode 15+ Setup & Run Guide (macOS)

You can generate the Xcode project **automatically in one command** using [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml` is included), or set it up manually in Xcode 15+.

### Option A — One-Command Project Generation (Recommended on macOS)
```bash
brew install xcodegen
xcodegen generate
open MoneyTracker.xcodeproj
```
This wires up both `MoneyTracker` and `MoneyTrackerTests`, `Info.plist`, `MoneyTracker.entitlements`, `PrivacyInfo.xcprivacy`, `Assets.xcassets`, and `Localizable.xcstrings` (`en` + `id`) automatically. Then press **`Cmd + R`** to run or **`Cmd + U`** to execute all 7 unit test suites.

### Option B — Manual Setup in Xcode 15+
Follow these steps on macOS to create the Xcode project manually in under 3 minutes.

### Step 1 — Create the Xcode 15+ iOS App Project
1. Open **Xcode 15.0 or newer** (Xcode 15.4 / 16+ recommended) and select **File → New → Project…**.
2. Choose **iOS → App** and click **Next**.
3. Configure the project options:
   - **Product Name**: `MoneyTracker`
   - **Organization Identifier**: `com.william` (producing bundle ID `com.william.MoneyTracker`, or your own Apple Developer reverse-DNS identifier)
   - **Interface**: **SwiftUI**
   - **Storage**: **SwiftData**
   - **Language**: **Swift**
   - Check **Include Tests** (creates the `MoneyTrackerTests` unit test target; you can delete the UI test target if Xcode creates one).
4. Save the Xcode project so that its `MoneyTracker/` source folder aligns with (or is ready to receive) the files in this repository.
5. Select the **MoneyTracker** project root in the Project Navigator → **General** tab → set **Minimum Deployments** to **iOS 17.0**.
6. Delete Xcode's auto-generated template files (`ContentView.swift`, `Item.swift`, and the template `MoneyTrackerApp.swift` / `Assets.xcassets`) by choosing **Move to Trash**.

### Step 2 — Import Source Folders & Configuration Files
1. In Xcode's Project Navigator, right-click the **`MoneyTracker`** app group and choose **Add Files to "MoneyTracker"…** (ensure **Copy items if needed** is checked if importing from outside, **Create groups** is selected, and target **`MoneyTracker`** is checked — *do NOT check `MoneyTrackerTests` yet*):
   - Add **`MoneyTrackerApp.swift`**
   - Add the folders: **`App`**, **`Models`**, **`Services`**, **`Utilities`**, **`ViewModels`**, **`Views`**, **`iCloudSync`**, **`Preview`**, and **`Resources`** (including `Assets.xcassets` and the String Catalog `Localizable.xcstrings`).
   - Add **`PrivacyInfo.xcprivacy`** (ensure its Target Membership includes **`MoneyTracker`** under *Copy Bundle Resources*).
2. Place **`Info.plist`** and **`MoneyTracker.entitlements`** inside the `MoneyTracker/` folder and wire them in **Target `MoneyTracker` → Build Settings**:
   - Set **Info.plist File** (`INFOPLIST_FILE`) to `MoneyTracker/Info.plist` (if Xcode 15 has **Generate Info.plist File** set to `Yes`, keep `Yes` and verify under the **Info** tab that `NSFaceIDUsageDescription` and `ITSAppUsesNonExemptEncryption = NO` are merged, or set **Generate Info.plist File** to `No` if providing a full `Info.plist`).
   - Set **Code Signing Entitlements** (`CODE_SIGN_ENTITLEMENTS`) to `MoneyTracker/MoneyTracker.entitlements`.

### Step 3 — Enable Required Capabilities
1. Select the **`MoneyTracker`** target → **Signing & Capabilities**:
   - Select your **Team** (note: `Data Protection` requires a paid Apple Developer account for physical-device provisioning; when building for the **iOS Simulator** or with a Personal/Free Apple ID, if Xcode reports a provisioning error for `com.apple.developer.default-data-protection`, you may temporarily clear **Code Signing Entitlements** for Simulator/Personal-Team runs — `PersistenceController` still applies `FileProtectionType.complete` programmatically via `FileManager`).
   - Click **+ Capability** → add **Data Protection** (verifies `NSFileProtectionComplete` in `MoneyTracker.entitlements`).
2. Verify **Face ID Usage Description** under the **`MoneyTracker`** target → **Info** tab:
   - Key: `Privacy - Face ID Usage Description` (`NSFaceIDUsageDescription`)
   - Value: `Unlock MoneyTracker to view and manage your personal financial records.`
3. **Local Notifications**: No special entitlement is required for local budget notifications; `NotificationService` requests `UNUserNotificationCenter` authorization on demand when notifications are enabled in Settings.

### Step 4 — (Optional) Enable the `iCloudSync` CloudKit Module
> **Default Posture**: Leave this **disabled** for 100% offline storage. Only complete these steps if you want private iCloud device-to-device sync.

1. Open `MoneyTracker/iCloudSync/CloudSyncConfiguration.swift` and verify or update `containerIdentifier` (default: `"iCloud.com.william.MoneyTracker"`) to match your Apple Developer Team's CloudKit container ID.
2. Open `MoneyTracker/MoneyTracker.entitlements` and uncomment `com.apple.developer.icloud-container-identifiers` and `com.apple.developer.icloud-services`, matching the same container ID (`iCloud.com.william.MoneyTracker`).
3. In **Target `MoneyTracker` → Signing & Capabilities**:
   - Click **+ Capability** → **iCloud** → check **CloudKit** and select/create container `iCloud.com.william.MoneyTracker`.
   - Click **+ Capability** → **Background Modes** → check **Remote notifications** (required by SwiftData + CloudKit silent push mirroring).

### Step 5 — Configure `MoneyTrackerTests` & Run All 7 XCTest Suites
1. In the Project Navigator, delete the template `MoneyTrackerTests.swift` file generated by Xcode.
2. Right-click the **`MoneyTrackerTests`** group → **Add Files to "MoneyTracker"…**:
   - Select all **7 test files** inside `MoneyTracker/MoneyTrackerTests/`:
     1. `AuthAndKeychainTests.swift` — PBKDF2 passcode verification & parameter guards, constant-time hashing, 5-attempt exponential lockout, `NSURLIsExcludedFromBackupKey` backup exclusion, `Personalization` greetings/initials/stealth masking, `InMemorySecureStore` persistence, and 7-point `SecurityAuditService` checks.
     2. `BudgetServiceTests.swift` — Exact `Decimal` 80% / 100% threshold math, downward percentage rounding, transfer exclusion, and alert state-machine transitions.
     3. `CSVServiceTests.swift` — RFC 4180 tokenization, formula-injection bijection, 5 MB / row bounds, all-or-nothing rollback on malformed rows, and idempotent multiset re-imports.
     4. `CurrencyFormatterTests.swift` — 0-decimal (`IDR`, `JPY`) vs. 2-decimal (`USD`, `EUR`) formatting, locale-specific parsing, and malformed input rejection.
     5. `RecurringServiceTests.swift` — End-of-month `startDate + n * frequency` non-drift behavior, multi-period foreground catch-up, end-date deactivation, and duplicate-day prevention.
     6. `SecureExportServiceTests.swift` — AES-256-GCM `.mtenc` round-trip encryption/decryption, weak passphrase rejection, wrong passphrase rejection, and AAD header/ciphertext tamper detection.
     7. `TransferAndInsightsTests.swift` — Atomic dual-leg transfers, currency-mismatch & same-account guards, atomic pair deletion, non-inflation of income/expense totals, `SavingsGoal` math, and `InsightsService` pace/runway calculations.
   - Ensure **Target Membership** is checked **only** for **`MoneyTrackerTests`**.
3. Verify in **Target `MoneyTrackerTests` → General** that **Host Application** is set to **`MoneyTracker`** and **Allow testing Host Application APIs** (`@testable import MoneyTracker`) is enabled.
4. Select an iOS 17+ Simulator (e.g., **iPhone 15 Pro**) and press:
   - **`Cmd + R`** to build and launch **MoneyTracker**.
   - **`Cmd + U`** to execute all **7 XCTest suites**.

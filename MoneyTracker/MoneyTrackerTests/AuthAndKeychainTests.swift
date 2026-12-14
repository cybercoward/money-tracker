import XCTest
@testable import MoneyTracker

@MainActor
final class AuthAndKeychainTests: XCTestCase {

    // MARK: - Helpers

    private func makeFixture() -> (store: InMemorySecureStore, settings: SettingsStore, auth: AuthService) {
        let store = InMemorySecureStore()
        let settings = SettingsStore(store: store)
        let auth = AuthService(settings: settings)
        return (store, settings, auth)
    }

    private func assertInvalidPasscode(
        _ candidate: String,
        auth: AuthService,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try auth.setPasscode(candidate), "Expected rejection for \(candidate)", file: file, line: line) { error in
            XCTAssertEqual(error as? ValidationError, .invalidPasscode, file: file, line: line)
        }
    }

    // MARK: - Passcode Validation & Setup

    func testSetValidSixDigitPasscodeStoresSaltedHashAndEnablesColdLock() throws {
        let (store, settings, auth) = makeFixture()
        XCTAssertFalse(settings.hasPasscode)
        XCTAssertFalse(settings.isLockEnabled)
        XCTAssertFalse(auth.isLocked)

        // Cannot enable lock before setting a passcode
        XCTAssertThrowsError(try auth.enableLock()) { error in
            XCTAssertEqual(error as? ValidationError, .invalidPasscode)
        }

        try auth.setPasscode("482910")
        XCTAssertTrue(settings.hasPasscode)

        let record = try XCTUnwrap(settings.passcodeRecord)
        XCTAssertEqual(record.salt.count, 16)
        XCTAssertEqual(record.hash.count, 32)
        XCTAssertNotEqual(record.hash, Data("482910".utf8))
        XCTAssertNil(store.data(for: "security.passcodeHash")?.range(of: Data("482910".utf8)))

        try auth.enableLock()
        XCTAssertTrue(settings.isLockEnabled)

        // Simulating a cold launch starts locked when lock + passcode are configured
        let coldLaunchAuth = AuthService(settings: settings)
        XCTAssertTrue(coldLaunchAuth.isLocked)
    }

    func testRejectsNonSixDigitAndNonASCIIPasscodes() {
        let (_, settings, auth) = makeFixture()

        let invalidCandidates = [
            "",
            "12345",        // too short
            "1234567",      // too long
            "12345a",       // ASCII letter
            "12 456",       // whitespace
            "123-56",       // punctuation
            "١٢٣٤٥٦",       // 6 Arabic-Indic digits (isNumber == true, isASCII == false)
            "１２３４５６"    // 6 fullwidth digits (isNumber == true, isASCII == false)
        ]

        for candidate in invalidCandidates {
            assertInvalidPasscode(candidate, auth: auth)
        }
        XCTAssertFalse(settings.hasPasscode)
    }

    // MARK: - Unlocking & Exponential Lockout

    func testUnlockWithCorrectPasscodeClearsLockState() throws {
        let (_, settings, auth) = makeFixture()
        try auth.setPasscode("739204")
        try auth.enableLock()
        auth.lock()
        XCTAssertTrue(auth.isLocked)

        XCTAssertEqual(auth.verifyPasscode("739204"), .success)
        XCTAssertFalse(auth.isLocked)
        XCTAssertEqual(settings.failedAttempts, 0)
        XCTAssertNil(settings.lockoutUntil)
    }

    func testExponentialLockoutAfterFiveWrongAttempts() throws {
        let (_, settings, auth) = makeFixture()
        try auth.setPasscode("123456")
        try auth.enableLock()
        auth.lock()

        // First 4 wrong attempts warn with remaining free attempts
        XCTAssertEqual(auth.verifyPasscode("000000"), .wrong(attemptsBeforeLockout: 4))
        XCTAssertEqual(auth.verifyPasscode("000000"), .wrong(attemptsBeforeLockout: 3))
        XCTAssertEqual(auth.verifyPasscode("000000"), .wrong(attemptsBeforeLockout: 2))
        XCTAssertEqual(auth.verifyPasscode("000000"), .wrong(attemptsBeforeLockout: 1))
        XCTAssertNil(settings.lockoutUntil)
        XCTAssertTrue(auth.isLocked)

        // 5th wrong attempt (AuthService.freeAttempts) triggers initial 30-second lockout
        XCTAssertEqual(auth.verifyPasscode("000000"), .lockedOut(secondsRemaining: 30))
        XCTAssertEqual(settings.failedAttempts, AuthService.freeAttempts)
        XCTAssertNotNil(settings.lockoutUntil)

        // While locked out, even the correct passcode is rejected without unlocking
        let duringLockout = auth.verifyPasscode("123456")
        if case .lockedOut(let remaining) = duringLockout {
            XCTAssertGreaterThan(remaining, 0)
            XCTAssertLessThanOrEqual(remaining, 30)
        } else {
            XCTFail("Expected .lockedOut while lockout timer is active, got \(duringLockout)")
        }
        XCTAssertTrue(auth.isLocked)

        // Expire first lockout -> 6th failure doubles delay to 60s
        settings.lockoutUntil = Date().addingTimeInterval(-1)
        XCTAssertEqual(auth.verifyPasscode("000000"), .lockedOut(secondsRemaining: 60))

        // Expire second lockout -> 7th failure doubles delay to 120s
        settings.lockoutUntil = Date().addingTimeInterval(-1)
        XCTAssertEqual(auth.verifyPasscode("000000"), .lockedOut(secondsRemaining: 120))

        // After lockout expires, correct passcode unlocks and resets counters
        settings.lockoutUntil = Date().addingTimeInterval(-1)
        XCTAssertEqual(auth.verifyPasscode("123456"), .success)
        XCTAssertFalse(auth.isLocked)
        XCTAssertEqual(settings.failedAttempts, 0)
        XCTAssertNil(settings.lockoutUntil)
    }

    func testLockoutPersistsAcrossNewAuthServiceAndSettingsStoreInstances() throws {
        let (store, settings, auth1) = makeFixture()
        try auth1.setPasscode("654321")
        try auth1.enableLock()
        auth1.lock()

        for _ in 1...AuthService.freeAttempts {
            _ = auth1.verifyPasscode("111111")
        }
        XCTAssertNotNil(settings.lockoutUntil)

        // New AuthService sharing the same SettingsStore
        let auth2 = AuthService(settings: settings)
        XCTAssertTrue(auth2.isLocked)
        if case .lockedOut(let remaining) = auth2.verifyPasscode("654321") {
            XCTAssertGreaterThan(remaining, 0)
            XCTAssertLessThanOrEqual(remaining, 30)
        } else {
            XCTFail("Expected lockout to persist across new AuthService instance")
        }
        XCTAssertTrue(auth2.isLocked)

        // Full relaunch simulation: brand-new SettingsStore + AuthService over the same SecureStore
        let reloadedSettings = SettingsStore(store: store)
        let auth3 = AuthService(settings: reloadedSettings)
        XCTAssertEqual(reloadedSettings.failedAttempts, AuthService.freeAttempts)
        XCTAssertTrue(auth3.isLocked)
        if case .lockedOut(let remaining) = auth3.verifyPasscode("654321") {
            XCTAssertGreaterThan(remaining, 0)
        } else {
            XCTFail("Expected lockout to persist in SecureStore across app relaunch")
        }
    }

    // MARK: - confirmPasscode & disableLock

    func testConfirmPasscodeDoesNotMutateLockStateOrFailureCount() throws {
        let (_, settings, auth) = makeFixture()
        try auth.setPasscode("246810")
        try auth.enableLock()

        // While unlocked
        XCTAssertFalse(auth.isLocked)
        XCTAssertFalse(auth.confirmPasscode("000000"))
        XCTAssertFalse(auth.isLocked)
        XCTAssertEqual(settings.failedAttempts, 0)
        XCTAssertTrue(auth.confirmPasscode("246810"))
        XCTAssertFalse(auth.isLocked)

        // While locked: confirmPasscode returns true for valid code without unlocking
        auth.lock()
        XCTAssertTrue(auth.isLocked)
        XCTAssertTrue(auth.confirmPasscode("246810"))
        XCTAssertTrue(auth.isLocked)
        XCTAssertFalse(auth.confirmPasscode("999999"))
        XCTAssertTrue(auth.isLocked)
        XCTAssertEqual(settings.failedAttempts, 0)
    }

    func testDisableLockClearsPasscodeHashSaltAndSecurityFlags() throws {
        let (store, settings, auth) = makeFixture()
        try auth.setPasscode("135790")
        try auth.enableLock()
        settings.isBiometricsEnabled = true
        settings.biometricDomainState = Data([0xAA, 0xBB, 0xCC])
        settings.failedAttempts = 3
        settings.lockoutUntil = Date().addingTimeInterval(60)
        auth.lock()
        XCTAssertTrue(auth.isLocked)

        auth.disableLock()

        XCTAssertFalse(auth.isLocked)
        XCTAssertFalse(settings.isLockEnabled)
        XCTAssertFalse(settings.isBiometricsEnabled)
        XCTAssertFalse(settings.hasPasscode)
        XCTAssertNil(settings.passcodeRecord)
        XCTAssertEqual(settings.failedAttempts, 0)
        XCTAssertNil(settings.lockoutUntil)
        XCTAssertNil(settings.biometricDomainState)
        XCTAssertNil(store.data(for: "security.passcodeHash"))
        XCTAssertNil(store.data(for: "security.passcodeSalt"))
    }

    // MARK: - SettingsStore Persistence in SecureStore

    func testSettingsStorePersistsPreferencesInSecureStore() throws {
        let store = InMemorySecureStore()
        let initial = SettingsStore(store: store)

        // Default values on clean install
        XCTAssertEqual(initial.currencyCode, "IDR")
        XCTAssertEqual(initial.autoLockSeconds, 0)
        XCTAssertFalse(initial.isLockEnabled)
        XCTAssertFalse(initial.isBiometricsEnabled)
        XCTAssertFalse(initial.isCloudSyncEnabled)
        XCTAssertTrue(initial.areBudgetNotificationsEnabled)
        XCTAssertFalse(initial.notificationsShowCategory)

        // Mutate preferences
        initial.currencyCode = "USD"
        initial.autoLockSeconds = 300
        initial.isLockEnabled = true
        initial.isBiometricsEnabled = true
        initial.isCloudSyncEnabled = true
        initial.areBudgetNotificationsEnabled = false
        initial.notificationsShowCategory = true

        // Verify raw SecureStore persistence
        XCTAssertEqual(store.data(for: "settings.currency"), Data("USD".utf8))
        XCTAssertEqual(store.data(for: "settings.autoLockSeconds"), Data("300".utf8))
        XCTAssertEqual(store.data(for: "settings.budgetNotifications"), Data("0".utf8))
        XCTAssertEqual(store.data(for: "settings.notificationShowsCategory"), Data("1".utf8))

        // Reload from the same SecureStore
        let reloaded = SettingsStore(store: store)
        XCTAssertEqual(reloaded.currencyCode, "USD")
        XCTAssertEqual(reloaded.autoLockSeconds, 300)
        XCTAssertTrue(reloaded.isLockEnabled)
        XCTAssertTrue(reloaded.isBiometricsEnabled)
        XCTAssertTrue(reloaded.isCloudSyncEnabled)
        XCTAssertFalse(reloaded.areBudgetNotificationsEnabled)
        XCTAssertTrue(reloaded.notificationsShowCategory)

        // Corrupt/unsupported values in SecureStore fall back to safe defaults
        try store.set(Data("NOT_A_CURRENCY".utf8), for: "settings.currency")
        try store.set(Data("999".utf8), for: "settings.autoLockSeconds")
        let sanitized = SettingsStore(store: store)
        XCTAssertEqual(sanitized.currencyCode, CurrencyCatalog.defaultCode)
        XCTAssertEqual(sanitized.autoLockSeconds, 0)
    }

    // MARK: - Crypto Parameter Guards

    func testCryptoRandomBytesRejectsZeroCountAndProducesRequestedLength() throws {
        XCTAssertThrowsError(try Crypto.randomBytes(0)) { error in
            guard case CryptoError.randomFailed = error else {
                XCTFail("Expected CryptoError.randomFailed, got \(error)")
                return
            }
        }

        XCTAssertThrowsError(try Crypto.randomBytes(-4)) { error in
            guard case CryptoError.randomFailed = error else {
                XCTFail("Expected CryptoError.randomFailed, got \(error)")
                return
            }
        }

        let random = try Crypto.randomBytes(16)
        XCTAssertEqual(random.count, 16)
    }

    func testCryptoPBKDF2RejectsWeakParameters() throws {
        let validSalt = Data(repeating: 0xAB, count: 16)

        // Empty salt rejected
        XCTAssertThrowsError(
            try Crypto.pbkdf2(password: "482910", salt: Data(), iterations: 100_000, keyLength: 32)
        ) { error in
            guard case CryptoError.derivationFailed = error else {
                XCTFail("Expected CryptoError.derivationFailed for empty salt, got \(error)")
                return
            }
        }

        // < 100_000 iterations rejected
        XCTAssertThrowsError(
            try Crypto.pbkdf2(password: "482910", salt: validSalt, iterations: 99_999, keyLength: 32)
        ) { error in
            guard case CryptoError.derivationFailed = error else {
                XCTFail("Expected CryptoError.derivationFailed for < 100_000 iterations, got \(error)")
                return
            }
        }

        // < 16 keyLength rejected
        XCTAssertThrowsError(
            try Crypto.pbkdf2(password: "482910", salt: validSalt, iterations: 100_000, keyLength: 15)
        ) { error in
            guard case CryptoError.derivationFailed = error else {
                XCTFail("Expected CryptoError.derivationFailed for < 16 keyLength, got \(error)")
                return
            }
        }

        // Minimum valid boundary succeeds
        let derived = try Crypto.pbkdf2(
            password: "482910",
            salt: validSalt,
            iterations: 100_000,
            keyLength: 16
        )
        XCTAssertEqual(derived.count, 16)
    }

    // MARK: - Device Backup Exclusion

    func testExcludeFromDeviceBackupsMarksDirectoryResourceValue() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent(
            "MoneyTrackerBackupTest-\(UUID().uuidString)",
            isDirectory: true
        )
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        PersistenceController.excludeFromDeviceBackups(tempDir)

        let freshURL = URL(fileURLWithPath: tempDir.path, isDirectory: true)
        let values = try freshURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    // MARK: - Personalization Helpers

    func testPersonalizationDefaultsInitialsGreetingsAndStealthMasking() throws {
        XCTAssertEqual(Personalization.defaultOwnerName, "William")
        XCTAssertEqual(Personalization.initials(for: "William"), "W")
        XCTAssertEqual(Personalization.initials(for: "William Tan"), "WT")
        XCTAssertEqual(Personalization.initials(for: "   "), "W")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeDate(hour: Int) throws -> Date {
            let components = DateComponents(
                calendar: calendar,
                timeZone: calendar.timeZone,
                year: 2026,
                month: 5,
                day: 15,
                hour: hour,
                minute: 0
            )
            return try XCTUnwrap(components.date)
        }

        let morning = Personalization.greeting(
            ownerName: "William",
            now: try makeDate(hour: 8),
            calendar: calendar
        )
        let afternoon = Personalization.greeting(
            ownerName: "William",
            now: try makeDate(hour: 14),
            calendar: calendar
        )
        let evening = Personalization.greeting(
            ownerName: "William",
            now: try makeDate(hour: 21),
            calendar: calendar
        )

        XCTAssertFalse(morning.isEmpty)
        XCTAssertTrue(morning.contains("William"))
        XCTAssertFalse(afternoon.isEmpty)
        XCTAssertTrue(afternoon.contains("William"))
        XCTAssertFalse(evening.isEmpty)
        XCTAssertTrue(evening.contains("William"))
        XCTAssertEqual(Set([morning, afternoon, evening]).count, 3)

        XCTAssertEqual(
            Personalization.displayAmount("Rp1.500.000", currencyCode: "IDR", isHidden: true),
            "IDR ••••••"
        )
        XCTAssertEqual(
            Personalization.displayAmount("Rp1.500.000", currencyCode: "IDR", isHidden: false),
            "Rp1.500.000"
        )
    }

    // MARK: - Personalization & Privacy Settings Persistence

    func testSettingsStorePersonalizationDefaultsSanitizationAndRoundTrip() {
        let store = InMemorySecureStore()
        let initial = SettingsStore(store: store)

        XCTAssertEqual(initial.ownerName, "William")
        XCTAssertEqual(initial.appTheme, .emerald)
        XCTAssertFalse(initial.areBalancesHidden)
        XCTAssertTrue(initial.blockScreenCapture)

        // Mutate including control / bidi-override characters and surrounding whitespace
        initial.ownerName = "  William Tan\u{0007}\u{202E}\n "
        initial.appTheme = .indigo
        initial.areBalancesHidden = true
        initial.blockScreenCapture = false

        // In memory keeps inner/edge spaces (typing-friendly) but drops control/bidi chars;
        // the persisted value is fully trimmed.
        XCTAssertEqual(initial.ownerName.trimmingCharacters(in: .whitespaces), "William Tan")
        XCTAssertFalse(initial.ownerName.unicodeScalars.contains { $0.value == 0x0007 || $0.value == 0x202E || $0 == "\n" })
        XCTAssertEqual(store.data(for: "settings.ownerName"), Data("William Tan".utf8))
        XCTAssertEqual(store.data(for: "settings.appTheme"), Data("indigo".utf8))
        XCTAssertEqual(store.data(for: "settings.balancesHidden"), Data("1".utf8))
        XCTAssertEqual(store.data(for: "settings.blockScreenCapture"), Data("0".utf8))

        // Reload in a fresh SettingsStore over the same InMemorySecureStore
        let reloaded = SettingsStore(store: store)
        XCTAssertEqual(reloaded.ownerName, "William Tan")
        XCTAssertEqual(reloaded.appTheme, .indigo)
        XCTAssertTrue(reloaded.areBalancesHidden)
        XCTAssertFalse(reloaded.blockScreenCapture)
    }

    // MARK: - SecurityAuditService Check Coverage

    func testSecurityAuditEvaluateIncludesAllRequiredCheckIDs() throws {
        let (_, settings, auth) = makeFixture()

        let items = SecurityAuditService.evaluate(auth: auth, settings: settings)
        let ids = Set(items.map(\.id))

        let requiredIDs: Set<String> = [
            "devicePasscode",
            "appLock",
            "fileProtection",
            "backupExclusion",
            "screenCaptureShield",
            "networkPosture"
        ]
        XCTAssertTrue(requiredIDs.isSubset(of: ids), "Missing expected check IDs in \(ids)")

        // Verify posture reactions when toggling app lock, screen capture shield, and cloud sync
        XCTAssertEqual(items.first(where: { $0.id == "appLock" })?.level, .advisory)
        XCTAssertEqual(items.first(where: { $0.id == "screenCaptureShield" })?.level, .secure)
        XCTAssertEqual(items.first(where: { $0.id == "networkPosture" })?.level, .secure)

        try auth.setPasscode("839201")
        try auth.enableLock()
        settings.blockScreenCapture = false
        settings.isCloudSyncEnabled = true

        let updated = SecurityAuditService.evaluate(auth: auth, settings: settings)
        XCTAssertEqual(updated.first(where: { $0.id == "appLock" })?.level, .secure)
        XCTAssertEqual(updated.first(where: { $0.id == "screenCaptureShield" })?.level, .advisory)
        XCTAssertEqual(updated.first(where: { $0.id == "networkPosture" })?.level, .advisory)
    }
}

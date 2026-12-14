import Foundation
import Observation

/// All app settings, persisted in the Keychain (never UserDefaults).
@MainActor
@Observable
final class SettingsStore {
    private enum Key {
        static let currency = "settings.currency"
        static let ownerName = "settings.ownerName"
        static let appTheme = "settings.appTheme"
        static let balancesHidden = "settings.balancesHidden"
        static let blockScreenCapture = "settings.blockScreenCapture"
        static let onboardingDone = "settings.hasCompletedOnboarding"
        static let lockEnabled = "settings.lockEnabled"
        static let biometrics = "settings.biometricsEnabled"
        static let autoLock = "settings.autoLockSeconds"
        static let cloud = "settings.cloudSyncEnabled"
        static let notifications = "settings.budgetNotifications"
        static let notificationDetails = "settings.notificationShowsCategory"
        static let passcodeSalt = "security.passcodeSalt"
        static let passcodeHash = "security.passcodeHash"
        static let failedAttempts = "security.failedAttempts"
        static let lockoutUntil = "security.lockoutUntil"
        static let biometricState = "security.biometricDomainState"
    }

    /// Selectable auto-lock delays in seconds. 0 = lock immediately on background.
    static let autoLockOptions: [Int] = [0, 30, 60, 300]

    @ObservationIgnored private let store: SecureStore

    var currencyCode: String { didSet { writeString(currencyCode, Key.currency) } }
    var ownerName: String {
        didSet {
            // In memory: strip only dangerous characters (control / bidi) so the bound
            // TextField still accepts a space between words. On disk: fully trimmed.
            // Correct whether or not the reassignment below re-enters `didSet`.
            let live = String(InputValidator.sanitize(ownerName, trim: false).prefix(InputValidator.maxNameLength))
            writeString(InputValidator.sanitize(live), Key.ownerName)
            if live != ownerName { ownerName = live }
        }
    }
    var appTheme: AppTheme { didSet { writeString(appTheme.rawValue, Key.appTheme) } }
    /// Shoulder-surfing stealth mask: hides exact balances on screen with a 1-tap toggle.
    var areBalancesHidden: Bool { didSet { writeString(areBalancesHidden ? "1" : "0", Key.balancesHidden) } }
    /// Blocks iOS Screen Recording and AirPlay Mirroring while viewing financial screens.
    var blockScreenCapture: Bool { didSet { writeString(blockScreenCapture ? "1" : "0", Key.blockScreenCapture) } }
    /// Tracks whether William completed the first-launch personalized quick setup sheet.
    var hasCompletedOnboarding: Bool { didSet { writeString(hasCompletedOnboarding ? "1" : "0", Key.onboardingDone) } }
    var isLockEnabled: Bool { didSet { writeString(isLockEnabled ? "1" : "0", Key.lockEnabled) } }
    var isBiometricsEnabled: Bool { didSet { writeString(isBiometricsEnabled ? "1" : "0", Key.biometrics) } }
    var autoLockSeconds: Int { didSet { writeString(String(autoLockSeconds), Key.autoLock) } }
    var isCloudSyncEnabled: Bool { didSet { writeString(isCloudSyncEnabled ? "1" : "0", Key.cloud) } }
    var areBudgetNotificationsEnabled: Bool { didSet { writeString(areBudgetNotificationsEnabled ? "1" : "0", Key.notifications) } }
    /// Off by default: a lock-screen banner should not reveal what you spend money on.
    var notificationsShowCategory: Bool { didSet { writeString(notificationsShowCategory ? "1" : "0", Key.notificationDetails) } }
    /// Cached in memory so SwiftUI redraws and scene transitions do not hit Keychain IPC repeatedly.
    private(set) var hasPasscode: Bool

    init(store: SecureStore = KeychainStore()) {
        self.store = store
        func read(_ key: String) -> String? {
            store.data(for: key).flatMap { String(data: $0, encoding: .utf8) }
        }
        let storedCurrency = read(Key.currency) ?? CurrencyCatalog.defaultCode
        currencyCode = CurrencyCatalog.isValid(storedCurrency) ? storedCurrency : CurrencyCatalog.defaultCode
        let storedOwner = read(Key.ownerName)
        ownerName = storedOwner.map { String(InputValidator.sanitize($0).prefix(InputValidator.maxNameLength)) }
            ?? Personalization.defaultOwnerName
        appTheme = read(Key.appTheme).flatMap(AppTheme.init(rawValue:)) ?? .emerald
        areBalancesHidden = read(Key.balancesHidden) == "1"
        blockScreenCapture = (read(Key.blockScreenCapture) ?? "1") == "1"
        hasCompletedOnboarding = read(Key.onboardingDone) == "1"
        isLockEnabled = read(Key.lockEnabled) == "1"
        isBiometricsEnabled = read(Key.biometrics) == "1"
        let storedDelay = read(Key.autoLock).flatMap(Int.init) ?? 0
        autoLockSeconds = Self.autoLockOptions.contains(storedDelay) ? storedDelay : 0
        isCloudSyncEnabled = read(Key.cloud) == "1"
        areBudgetNotificationsEnabled = (read(Key.notifications) ?? "1") == "1"
        notificationsShowCategory = read(Key.notificationDetails) == "1"
        hasPasscode = store.data(for: Key.passcodeHash) != nil && store.data(for: Key.passcodeSalt) != nil
    }

    // MARK: Passcode record (hash + salt only; the passcode itself is never stored)

    var passcodeRecord: (salt: Data, hash: Data)? {
        guard let salt = store.data(for: Key.passcodeSalt),
              let hash = store.data(for: Key.passcodeHash) else { return nil }
        return (salt, hash)
    }

    func savePasscode(salt: Data, hash: Data) throws {
        try store.set(salt, for: Key.passcodeSalt)
        try store.set(hash, for: Key.passcodeHash)
        hasPasscode = true
    }

    func clearPasscode() {
        store.remove(Key.passcodeSalt)
        store.remove(Key.passcodeHash)
        hasPasscode = false
        failedAttempts = 0
        lockoutUntil = nil
        biometricDomainState = nil
    }

    // MARK: Brute-force throttling state (persisted so a relaunch does not reset it)

    var failedAttempts: Int {
        get { read(Key.failedAttempts).flatMap(Int.init) ?? 0 }
        set { writeString(String(newValue), Key.failedAttempts) }
    }

    var lockoutUntil: Date? {
        get { read(Key.lockoutUntil).flatMap(Double.init).map { Date(timeIntervalSince1970: $0) } }
        set {
            if let newValue {
                writeString(String(newValue.timeIntervalSince1970), Key.lockoutUntil)
            } else {
                store.remove(Key.lockoutUntil)
            }
        }
    }

    /// Opaque fingerprint of enrolled biometrics, used to detect newly added faces/fingers.
    var biometricDomainState: Data? {
        get { store.data(for: Key.biometricState) }
        set {
            if let newValue {
                try? store.set(newValue, for: Key.biometricState)
            } else {
                store.remove(Key.biometricState)
            }
        }
    }

    // MARK: Helpers

    private func read(_ key: String) -> String? {
        store.data(for: key).flatMap { String(data: $0, encoding: .utf8) }
    }

    private func writeString(_ value: String, _ key: String) {
        do {
            try store.set(Data(value.utf8), for: key)
        } catch {
            AppLogger.logFailure(AppLogger.security, "Saving a setting", error: error)
        }
    }
}

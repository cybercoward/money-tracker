import Foundation
import LocalAuthentication
import SwiftData

struct SecurityCheckItem: Identifiable, Equatable {
    enum Level { case secure, advisory, warning }
    let id: String
    let titleKey: String
    let detailKey: String
    let level: Level
}

/// Evaluates the runtime security posture (OWASP MASVS alignment) and supports emergency data wipe.
enum SecurityAuditService {

    @MainActor
    static func evaluate(auth: AuthService, settings: SettingsStore) -> [SecurityCheckItem] {
        var items: [SecurityCheckItem] = []

        // 1. Device passcode check
        var error: NSError?
        let hasDevicePasscode = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        items.append(SecurityCheckItem(
            id: "devicePasscode",
            titleKey: "security.audit.devicePasscode.title",
            detailKey: hasDevicePasscode ? "security.audit.devicePasscode.ok" : "security.audit.devicePasscode.warn",
            level: hasDevicePasscode ? .secure : .warning
        ))

        // 2. In-app passcode lock
        let appLockActive = settings.isLockEnabled && settings.hasPasscode
        items.append(SecurityCheckItem(
            id: "appLock",
            titleKey: "security.audit.appLock.title",
            detailKey: appLockActive ? "security.audit.appLock.ok" : "security.audit.appLock.warn",
            level: appLockActive ? .secure : .advisory
        ))

        // 3. Biometrics
        if auth.isBiometryAvailable {
            items.append(SecurityCheckItem(
                id: "biometrics",
                titleKey: "security.audit.biometrics.title",
                detailKey: settings.isBiometricsEnabled ? "security.audit.biometrics.ok" : "security.audit.biometrics.advisory",
                level: settings.isBiometricsEnabled ? .secure : .advisory
            ))
        }

        // 4. File protection
        items.append(SecurityCheckItem(
            id: "fileProtection",
            titleKey: "security.audit.fileProtection.title",
            detailKey: "security.audit.fileProtection.ok",
            level: .secure
        ))

        // 5. Unencrypted Device Backup Exclusion
        let backupExcluded = PersistenceController.isStoreExcludedFromBackup()
        items.append(SecurityCheckItem(
            id: "backupExclusion",
            titleKey: "security.audit.backup.title",
            detailKey: backupExcluded ? "security.audit.backup.ok" : "security.audit.backup.advisory",
            level: backupExcluded ? .secure : .advisory
        ))

        // 6. Screen Recording & Mirroring Shield
        items.append(SecurityCheckItem(
            id: "screenCaptureShield",
            titleKey: "security.audit.capture.title",
            detailKey: settings.blockScreenCapture ? "security.audit.capture.ok" : "security.audit.capture.warn",
            level: settings.blockScreenCapture ? .secure : .advisory
        ))

        // 7. Network / Cloud posture
        items.append(SecurityCheckItem(
            id: "networkPosture",
            titleKey: "security.audit.network.title",
            detailKey: settings.isCloudSyncEnabled ? "security.audit.network.icloud" : "security.audit.network.offline",
            level: settings.isCloudSyncEnabled ? .advisory : .secure
        ))

        return items
    }

    /// Wipes all financial records, budgets, rules, goals, and temporary exports, then re-seeds defaults.
    @MainActor
    static func wipeAllFinancialData(
        in context: ModelContext,
        currencyCode: String,
        notifications: NotificationService
    ) throws {
        SecureExportService.cleanUp()
        notifications.removeAll()

        // Delete dependents first so Account's `.deny` delete rule is satisfied cleanly.
        for tx in try context.fetch(FetchDescriptor<MoneyTransaction>()) { context.delete(tx) }
        for rule in try context.fetch(FetchDescriptor<RecurringRule>()) { context.delete(rule) }
        for budget in try context.fetch(FetchDescriptor<Budget>()) { context.delete(budget) }
        for goal in try context.fetch(FetchDescriptor<SavingsGoal>()) { context.delete(goal) }
        try context.save()

        for account in try context.fetch(FetchDescriptor<Account>()) { context.delete(account) }
        for category in try context.fetch(FetchDescriptor<Category>()) { context.delete(category) }
        try context.save()

        try DefaultData.seedIfNeeded(in: context, currencyCode: currencyCode)
    }
}

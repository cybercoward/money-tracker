import Foundation
import Observation
import SwiftData
import UserNotifications

/// Composition root: owns long-lived services and shared maintenance work.
@MainActor
@Observable
final class AppEnvironment {
    let settings: SettingsStore
    let auth: AuthService
    let notifications: NotificationService

    @ObservationIgnored private let presenter = NotificationPresenter()

    init(settings: SettingsStore? = nil) {
        let resolvedSettings = settings ?? SettingsStore()
        self.settings = resolvedSettings
        self.auth = AuthService(settings: resolvedSettings)
        self.notifications = NotificationService()
        UNUserNotificationCenter.current().delegate = presenter
    }

    /// Formatter for the user's default currency.
    var formatter: CurrencyFormatter {
        CurrencyFormatter(currencyCode: settings.currencyCode)
    }

    func formatter(for currencyCode: String) -> CurrencyFormatter {
        CurrencyFormatter(currencyCode: currencyCode)
    }

    /// First-launch seeding and removal of leftover export files.
    func bootstrap(context: ModelContext) {
        SecureExportService.cleanUp()
        do {
            try DefaultData.seedIfNeeded(in: context, currencyCode: settings.currencyCode)
        } catch {
            AppLogger.logFailure(AppLogger.persistence, "Seeding default data", error: error)
        }
    }

    /// Timestamp of the last scene-activation refresh (monotonic clock).
    @ObservationIgnored private var lastActivationRefresh: TimeInterval?

    /// Called from scene activation. Skips the work if it already ran in the last few
    /// seconds, because launch fires both `.task` and a scene-phase change, and quick
    /// app-switcher flicks (Control Center, notifications) would otherwise re-scan the
    /// database each time.
    func refreshOnActivation(context: ModelContext) async {
        let now = Crypto.monotonicSeconds()
        if let last = lastActivationRefresh, now - last < 5 { return }
        lastActivationRefresh = now
        await refresh(context: context)
    }

    /// Runs recurring catch-up, then evaluates budgets. Called directly after editing rules.
    func refresh(context: ModelContext) async {
        do {
            try RecurringService.generateDue(in: context)
        } catch {
            AppLogger.logFailure(AppLogger.persistence, "Recurring generation", error: error)
        }
        await evaluateBudgets(context: context)
    }

    /// Call after any transaction/budget change so alerts fire immediately.
    func afterDataChange(context: ModelContext) async {
        await evaluateBudgets(context: context)
    }

    private func evaluateBudgets(context: ModelContext) async {
        guard settings.areBudgetNotificationsEnabled else { return }
        let calendar = Calendar.current
        let (year, month) = calendar.yearAndMonth(of: Date())
        let range = DateRange.month(year: year, month: month, calendar: calendar)
        let start = range.start
        let end = range.end
        do {
            let budgets = try context.fetch(
                FetchDescriptor<Budget>(predicate: #Predicate { $0.year == year && $0.month == month })
            )
            guard !budgets.isEmpty else { return }
            let transactions = try context.fetch(
                FetchDescriptor<MoneyTransaction>(predicate: #Predicate { $0.date >= start && $0.date < end })
            )
            let alerts = BudgetService.collectAlerts(
                budgets: budgets,
                transactions: transactions,
                currencyCode: settings.currencyCode,
                calendar: calendar
            )
            if context.hasChanges { try context.save() }
            await notifications.deliver(alerts, showCategory: settings.notificationsShowCategory)
        } catch {
            AppLogger.logFailure(AppLogger.notifications, "Budget evaluation", error: error)
        }
    }
}

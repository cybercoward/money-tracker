import Foundation
import UserNotifications

/// Local-only budget alerts (no push, no network).
///
/// Privacy: the notification never contains amounts. The category name is included only when
/// the user opted in, because banners can be visible on a locked screen.
@MainActor
final class NotificationService {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            AppLogger.logFailure(AppLogger.notifications, "Notification authorization", error: error)
            return false
        }
    }

    func isAuthorized() async -> Bool {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    func deliver(_ alerts: [BudgetAlert], showCategory: Bool) async {
        guard !alerts.isEmpty, await isAuthorized() else { return }
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.sound = .default
            content.threadIdentifier = "budget"
            switch alert.level {
            case .warning:
                content.title = String(localized: "notification.budget.warning.title")
                content.body = showCategory
                    ? String(localized: "notification.budget.warning.bodyCategory \(alert.categoryName) \(alert.percent)")
                    : String(localized: "notification.budget.warning.body \(alert.percent)")
            case .exceeded:
                content.title = String(localized: "notification.budget.exceeded.title")
                content.body = showCategory
                    ? String(localized: "notification.budget.exceeded.bodyCategory \(alert.categoryName)")
                    : String(localized: "notification.budget.exceeded.body")
            }
            let identifier = "budget.\(alert.budgetID.uuidString).\(alert.level == .warning ? "80" : "100")"
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            } catch {
                AppLogger.logFailure(AppLogger.notifications, "Scheduling budget alert", error: error)
            }
        }
    }

    func removeAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }
}

/// Lets alerts show as banners while the app is in the foreground.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

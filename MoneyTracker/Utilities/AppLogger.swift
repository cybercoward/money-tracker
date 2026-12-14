import Foundation
import os

/// Privacy-safe logging.
///
/// Rules (OWASP MASVS-STORAGE / PRIVACY):
/// - Never log amounts, notes, account or category names, passcodes or file contents.
/// - Log only static messages and the *type* of an error, never its description,
///   because descriptions may embed user data (e.g. CSV cell values).
enum AppLogger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "MoneyTracker"

    static let persistence = Logger(subsystem: subsystem, category: "persistence")
    static let security = Logger(subsystem: subsystem, category: "security")
    static let csv = Logger(subsystem: subsystem, category: "csv")
    static let notifications = Logger(subsystem: subsystem, category: "notifications")
    static let general = Logger(subsystem: subsystem, category: "general")

    /// Logs an error as its type name only.
    static func logFailure(_ logger: Logger, _ context: StaticString, error: Error) {
        let typeName = String(describing: type(of: error))
        logger.error("\(context, privacy: .public) failed: \(typeName, privacy: .public)")
    }
}

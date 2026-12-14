import Foundation

/// Converts any error into a message that is safe to show.
///
/// Only errors we authored (`LocalizedError` types such as `ValidationError`, `CSVError`)
/// show their own text. Anything else (SwiftData, Keychain, file system) becomes a generic
/// message so internal details never reach the UI. The details go to the log by type only.
enum ErrorMessage {
    static func text(for error: Error) -> String {
        if error is ValidationError || error is CSVError || error is ExportError
            || error is CatalogError || error is FormError || error is BudgetFormError
            || error is TransferError || error is SecurityFormError {
            return (error as? LocalizedError)?.errorDescription ?? generic
        }
        AppLogger.logFailure(AppLogger.general, "Operation", error: error)
        return generic
    }

    static var generic: String { String(localized: "error.generic") }
}

import Foundation
import SwiftData

enum TransferError: LocalizedError, Equatable {
    case accountsRequired
    case sameAccount
    case currencyMismatch

    var errorDescription: String? {
        switch self {
        case .accountsRequired: String(localized: "transfer.error.accountsRequired")
        case .sameAccount: String(localized: "transfer.error.sameAccount")
        case .currencyMismatch: String(localized: "transfer.error.currencyMismatch")
        }
    }
}

/// Atomic account-to-account transfers.
///
/// Data-integrity design:
/// - A transfer creates two paired `MoneyTransaction` rows sharing one `transferPairID`:
///   an outgoing `.expense` on `source` and an incoming `.income` on `destination`.
/// - `BalanceService.balance(of:)` naturally reflects the deduction and addition, while
///   `BalanceService.totals(...)` and `BudgetService.spent(...)` exclude transfer legs so
///   moving cash between accounts never inflates income/expense charts or triggers budget alerts.
/// - Deleting either leg deletes both legs atomically in a single save.
enum TransferService {

    @MainActor
    @discardableResult
    static func createTransfer(
        from source: Account?,
        to destination: Account?,
        amount rawAmount: Decimal?,
        date: Date = Date(),
        note rawNote: String = "",
        in context: ModelContext
    ) throws -> UUID {
        guard let source, let destination else { throw TransferError.accountsRequired }
        guard source.id != destination.id else { throw TransferError.sameAccount }
        guard source.currencyCode == destination.currencyCode else { throw TransferError.currencyMismatch }

        let validAmount = try InputValidator.validateAmount(rawAmount, currencyCode: source.currencyCode)
        let cleanNote = try InputValidator.validateNote(rawNote)
        let pairID = UUID()

        let outgoingLabel = cleanNote.isEmpty
            ? String(localized: "transfer.note.to \(destination.name)")
            : cleanNote
        let incomingLabel = cleanNote.isEmpty
            ? String(localized: "transfer.note.from \(source.name)")
            : cleanNote

        let outgoing = MoneyTransaction(
            amount: validAmount,
            type: .expense,
            date: date,
            note: String(outgoingLabel.prefix(InputValidator.maxNoteLength)),
            account: source,
            category: nil,
            transferPairID: pairID
        )
        let incoming = MoneyTransaction(
            amount: validAmount,
            type: .income,
            date: date,
            note: String(incomingLabel.prefix(InputValidator.maxNoteLength)),
            account: destination,
            category: nil,
            transferPairID: pairID
        )

        context.insert(outgoing)
        context.insert(incoming)
        try context.save()
        return pairID
    }

    /// Deletes a transaction; if it belongs to a transfer pair, removes both legs atomically.
    @MainActor
    static func deleteTransactionOrPair(_ transaction: MoneyTransaction, in context: ModelContext) throws {
        if let pairID = transaction.transferPairID {
            let siblings = try context.fetch(
                FetchDescriptor<MoneyTransaction>(predicate: #Predicate { $0.transferPairID == pairID })
            )
            for item in siblings {
                context.delete(item)
            }
        } else {
            context.delete(transaction)
        }
        try context.save()
    }
}

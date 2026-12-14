import Foundation
import SwiftData

/// A single income or expense.
///
/// Named `MoneyTransaction` (not `Transaction`) to avoid clashing with `SwiftUI.Transaction`.
///
/// Data-integrity notes:
/// - `amount` is a `Decimal` and always positive; `type` supplies the sign.
/// - `recurringRuleID` links generated items to their rule so catch-up generation
///   can detect duplicates and never double-post.
@Model
final class MoneyTransaction {
    var id: UUID = UUID()
    var amount: Decimal = 0
    var typeRaw: String = TransactionType.expense.rawValue
    var date: Date = Date()
    var note: String = ""
    var createdAt: Date = Date()
    var recurringRuleID: UUID?
    /// Shared ID linking the outgoing and incoming legs of an account-to-account transfer.
    var transferPairID: UUID?

    var account: Account?
    var category: Category?

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var isTransfer: Bool { transferPairID != nil }

    /// Positive for income, negative for expense.
    var signedAmount: Decimal {
        type == .income ? amount : -amount
    }

    init(
        amount: Decimal,
        type: TransactionType,
        date: Date = Date(),
        note: String = "",
        account: Account? = nil,
        category: Category? = nil,
        recurringRuleID: UUID? = nil,
        transferPairID: UUID? = nil
    ) {
        self.id = UUID()
        self.amount = amount
        self.typeRaw = type.rawValue
        self.date = date
        self.note = note
        self.account = account
        self.category = category
        self.recurringRuleID = recurringRuleID
        self.transferPairID = transferPairID
        self.createdAt = Date()
    }
}

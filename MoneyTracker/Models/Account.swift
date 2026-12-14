import Foundation
import SwiftData

/// A place money lives (cash, bank, e-wallet).
///
/// Data-integrity notes:
/// - All stored properties have defaults and relationships are optional so the schema
///   stays compatible with the optional CloudKit module.
/// - `.deny` on `transactions` makes SwiftData refuse to delete an account that still
///   has transactions. Users must archive it instead, so history is never orphaned.
/// - The balance is NOT stored; it is derived by `BalanceService`, so it cannot drift.
@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var typeRaw: String = AccountType.cash.rawValue
    var openingBalance: Decimal = 0
    var currencyCode: String = "IDR"
    var createdAt: Date = Date()
    var isArchived: Bool = false

    @Relationship(deleteRule: .deny, inverse: \MoneyTransaction.account)
    var transactions: [MoneyTransaction]? = []

    @Relationship(deleteRule: .deny, inverse: \RecurringRule.account)
    var recurringRules: [RecurringRule]? = []

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .cash }
        set { typeRaw = newValue.rawValue }
    }

    init(
        name: String,
        type: AccountType = .cash,
        openingBalance: Decimal = 0,
        currencyCode: String = "IDR"
    ) {
        self.id = UUID()
        self.name = name
        self.typeRaw = type.rawValue
        self.openingBalance = openingBalance
        self.currencyCode = currencyCode
        self.createdAt = Date()
        self.isArchived = false
    }
}

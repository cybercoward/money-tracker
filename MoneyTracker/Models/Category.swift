import Foundation
import SwiftData

/// An income or expense category.
///
/// Default categories carry a `localizationKey` so their names follow the app language.
/// Custom categories store the name exactly as the user typed it.
@Model
final class Category {
    var id: UUID = UUID()
    var name: String = ""
    var symbolName: String = "tag.fill"
    var colorHex: String = "#8E8E93"
    var kindRaw: String = TransactionType.expense.rawValue
    var isDefault: Bool = false
    var localizationKey: String?
    var createdAt: Date = Date()

    /// Transactions are reassigned to a fallback category before a category is deleted
    /// (see `CategoryRepository` in the services stage); `.nullify` is a safety net only.
    @Relationship(deleteRule: .nullify, inverse: \MoneyTransaction.category)
    var transactions: [MoneyTransaction]? = []

    /// A budget is meaningless without its category.
    @Relationship(deleteRule: .cascade, inverse: \Budget.category)
    var budgets: [Budget]? = []

    @Relationship(deleteRule: .nullify, inverse: \RecurringRule.category)
    var recurringRules: [RecurringRule]? = []

    var kind: TransactionType {
        get { TransactionType(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    /// Localized for default categories, verbatim for custom ones.
    var displayName: String {
        if let key = localizationKey {
            return String(localized: String.LocalizationValue(key))
        }
        return name
    }

    /// Key of the category that receives orphaned transactions for a given kind.
    static func fallbackKey(for kind: TransactionType) -> String {
        switch kind {
        case .expense: "category.other.expense"
        case .income: "category.other.income"
        }
    }

    var isFallback: Bool {
        localizationKey == Category.fallbackKey(for: kind)
    }

    init(
        name: String,
        symbolName: String,
        colorHex: String,
        kind: TransactionType,
        isDefault: Bool = false,
        localizationKey: String? = nil
    ) {
        self.id = UUID()
        self.name = name
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.kindRaw = kind.rawValue
        self.isDefault = isDefault
        self.localizationKey = localizationKey
        self.createdAt = Date()
    }
}

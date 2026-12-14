import Foundation
import SwiftData

/// Default categories and the starter account, seeded once on first launch.
enum DefaultData {
    struct CategorySeed {
        let key: String
        let symbol: String
        let colorHex: String
        let kind: TransactionType
    }

    static let categories: [CategorySeed] = [
        // Expenses
        .init(key: "category.food", symbol: "fork.knife", colorHex: "#FF9500", kind: .expense),
        .init(key: "category.transport", symbol: "car.fill", colorHex: "#007AFF", kind: .expense),
        .init(key: "category.bills", symbol: "doc.text.fill", colorHex: "#AF52DE", kind: .expense),
        .init(key: "category.shopping", symbol: "bag.fill", colorHex: "#FF2D55", kind: .expense),
        .init(key: "category.health", symbol: "cross.case.fill", colorHex: "#FF3B30", kind: .expense),
        .init(key: "category.entertainment", symbol: "gamecontroller.fill", colorHex: "#5856D6", kind: .expense),
        .init(key: "category.education", symbol: "book.fill", colorHex: "#30B0C7", kind: .expense),
        .init(key: "category.other.expense", symbol: "ellipsis.circle.fill", colorHex: "#8E8E93", kind: .expense),
        // Income
        .init(key: "category.salary", symbol: "banknote.fill", colorHex: "#34C759", kind: .income),
        .init(key: "category.bonus", symbol: "gift.fill", colorHex: "#00C7BE", kind: .income),
        .init(key: "category.investment", symbol: "chart.line.uptrend.xyaxis", colorHex: "#32ADE6", kind: .income),
        .init(key: "category.other.income", symbol: "ellipsis.circle.fill", colorHex: "#8E8E93", kind: .income)
    ]

    /// Idempotent: does nothing if default categories already exist.
    @MainActor
    static func seedIfNeeded(in context: ModelContext, currencyCode: String) throws {
        let existing = try context.fetchCount(
            FetchDescriptor<Category>(predicate: #Predicate { $0.isDefault == true })
        )
        guard existing == 0 else { return }

        for seed in categories {
            context.insert(
                Category(
                    name: String(localized: String.LocalizationValue(seed.key)),
                    symbolName: seed.symbol,
                    colorHex: seed.colorHex,
                    kind: seed.kind,
                    isDefault: true,
                    localizationKey: seed.key
                )
            )
        }

        let accountCount = try context.fetchCount(FetchDescriptor<Account>())
        if accountCount == 0 {
            context.insert(
                Account(
                    name: String(localized: "account.default.cash"),
                    type: .cash,
                    openingBalance: 0,
                    currencyCode: currencyCode
                )
            )
        }
        try context.save()
    }
}

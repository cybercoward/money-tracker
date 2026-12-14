import Foundation

/// One slice of a category donut / breakdown list.
struct CategorySlice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let symbolName: String
    let colorHex: String
    let total: Decimal
    /// Share of all expenses, 0…1. Chart/UI only, never used for money maths.
    let fraction: Double

    static let uncategorizedID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Builds slices from `BalanceService.expenseBreakdown` output.
    static func make(from breakdown: [(category: Category?, total: Decimal)]) -> [CategorySlice] {
        let grand = breakdown.reduce(Decimal.zero) { $0 + $1.total }
        return breakdown.map { item in
            let share = grand > 0 ? NSDecimalNumber(decimal: item.total / grand).doubleValue : 0
            return CategorySlice(
                id: item.category?.id ?? uncategorizedID,
                name: item.category?.displayName ?? String(localized: "category.uncategorized"),
                symbolName: item.category?.symbolName ?? "questionmark.circle.fill",
                colorHex: item.category?.colorHex ?? "#8E8E93",
                total: item.total,
                fraction: share
            )
        }
    }
}

/// One bar group in the income-vs-expense trend chart.
struct TrendPoint: Identifiable, Equatable {
    let id: Date
    let date: Date
    let income: Decimal
    let expense: Decimal

    /// Chart-only conversions.
    var incomeValue: Double { NSDecimalNumber(decimal: income).doubleValue }
    var expenseValue: Double { NSDecimalNumber(decimal: expense).doubleValue }
}

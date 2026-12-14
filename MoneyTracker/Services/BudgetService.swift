import Foundation

enum BudgetStatus: Int, Comparable, Sendable {
    case safe
    case warning   // ≥ 80 %
    case exceeded  // ≥ 100 %

    static func < (lhs: BudgetStatus, rhs: BudgetStatus) -> Bool { lhs.rawValue < rhs.rawValue }
}

struct BudgetProgress: Identifiable, Sendable {
    let id: UUID
    let limit: Decimal
    let spent: Decimal
    let status: BudgetStatus

    var remaining: Decimal { limit - spent }

    /// Whole percent used, rounded down (79.9 % shows as 79, so "80 %" is never shown early).
    var percent: Int {
        guard limit > 0 else { return 0 }
        var ratio = spent * 100 / limit
        var floored = Decimal()
        NSDecimalRound(&floored, &ratio, 0, .down)
        return NSDecimalNumber(decimal: floored).intValue
    }

    /// UI-only value for ProgressView (clamped to 0…1). Never used for money maths.
    var fraction: Double {
        guard limit > 0 else { return 0 }
        let value = NSDecimalNumber(decimal: spent / limit).doubleValue
        return min(max(value, 0), 1)
    }
}

struct BudgetAlert: Equatable, Sendable {
    enum Level: Sendable { case warning, exceeded }
    let budgetID: UUID
    let categoryName: String
    let level: Level
    let percent: Int
}

/// Pure budget calculations plus the once-per-threshold alert state machine.
enum BudgetService {
    /// Exact decimal comparison: spent × 10 ≥ limit × 8  ⇔  spent ≥ 80 % of limit.
    static func status(spent: Decimal, limit: Decimal) -> BudgetStatus {
        guard limit > 0 else { return .safe }
        if spent >= limit { return .exceeded }
        if spent * 10 >= limit * 8 { return .warning }
        return .safe
    }

    /// Expense total for a category within a range (excludes internal account transfers).
    /// When `currencyCode` is supplied, only transactions from accounts in that currency are counted.
    static func spent(
        categoryID: UUID?,
        in range: DateRange,
        transactions: [MoneyTransaction],
        currencyCode: String? = nil
    ) -> Decimal {
        guard let categoryID else { return 0 }
        return transactions.reduce(Decimal.zero) { total, tx in
            guard tx.type == .expense,
                  !tx.isTransfer,
                  tx.category?.id == categoryID,
                  range.contains(tx.date) else { return total }
            if let currencyCode, tx.account?.currencyCode != currencyCode { return total }
            return total + tx.amount
        }
    }

    static func progress(
        for budget: Budget,
        transactions: [MoneyTransaction],
        currencyCode: String? = nil,
        calendar: Calendar = .current
    ) -> BudgetProgress {
        let range = DateRange.month(year: budget.year, month: budget.month, calendar: calendar)
        let spent = spent(
            categoryID: budget.category?.id,
            in: range,
            transactions: transactions,
            currencyCode: currencyCode
        )
        return BudgetProgress(
            id: budget.id,
            limit: budget.limit,
            spent: spent,
            status: status(spent: spent, limit: budget.limit)
        )
    }

    /// Evaluates budgets, flips their `notified…` flags, and returns alerts that are newly due.
    ///
    /// - Each threshold fires once per budget (budgets are per month).
    /// - Crossing 100 % directly marks the 80 % flag too, so you get one alert, not two.
    /// - If spending falls back under a threshold (a transaction was edited/deleted) the flag
    ///   resets so the alert can fire again if it is crossed once more.
    static func collectAlerts(
        budgets: [Budget],
        transactions: [MoneyTransaction],
        currencyCode: String? = nil,
        calendar: Calendar = .current
    ) -> [BudgetAlert] {
        var alerts: [BudgetAlert] = []
        for budget in budgets {
            let progress = progress(
                for: budget,
                transactions: transactions,
                currencyCode: currencyCode,
                calendar: calendar
            )
            let name = budget.category?.displayName ?? ""

            switch progress.status {
            case .exceeded:
                if !budget.notified100 {
                    alerts.append(BudgetAlert(budgetID: budget.id, categoryName: name, level: .exceeded, percent: progress.percent))
                }
                budget.notified100 = true
                budget.notified80 = true
            case .warning:
                if !budget.notified80 {
                    alerts.append(BudgetAlert(budgetID: budget.id, categoryName: name, level: .warning, percent: progress.percent))
                }
                budget.notified80 = true
                budget.notified100 = false
            case .safe:
                budget.notified80 = false
                budget.notified100 = false
            }
        }
        return alerts
    }
}

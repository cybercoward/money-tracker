import Foundation

struct FinancialHealthInsights: Equatable, Sendable {
    /// Monthly equivalent of all active expense recurring rules in `currencyCode`.
    let monthlyRecurringCommitment: Decimal
    /// Ratio of current-month spend vs elapsed-month share of previous-month spend (e.g. 115 = 15% faster pace).
    let spendingPacePercent: Int?
    /// Estimated months that current active balance can cover based on average monthly expense.
    let emergencyRunwayMonths: Decimal?
    /// Weekday index (1 = Sunday … 7 = Saturday in Gregorian) with the highest total expense in range.
    let highestSpendingWeekday: Int?
    /// Single largest non-transfer expense in the selected range.
    let largestExpenseAmount: Decimal?
    let largestExpenseCategory: String?
}

/// Pure, offline, Decimal-based financial intelligence and spending velocity calculations.
enum InsightsService {

    /// Normalizes active expense recurring rules into an estimated 30-day monthly commitment.
    static func monthlyRecurringCommitment(
        rules: [RecurringRule],
        currencyCode: String
    ) -> Decimal {
        var total = Decimal.zero
        for rule in rules where rule.isActive && rule.type == .expense {
            guard rule.account?.currencyCode == currencyCode else { continue }
            switch rule.frequency {
            case .daily:
                total += rule.amount * 30
            case .weekly:
                // 52 weeks / 12 months = 13 / 3
                total += (rule.amount * 13) / 3
            case .monthly:
                total += rule.amount
            }
        }
        return CurrencyFormatter(currencyCode: currencyCode).rounded(total)
    }

    /// Computes holistic insights for a selected date range and current financial state.
    static func evaluate(
        accounts: [Account],
        transactions: [MoneyTransaction],
        recurringRules: [RecurringRule],
        in range: DateRange,
        currencyCode: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> FinancialHealthInsights {
        let recurringMonthly = monthlyRecurringCommitment(rules: recurringRules, currencyCode: currencyCode)

        // 1. Spending pace comparing current month so far against pro-rated previous month.
        let currentMonthRange = DateRange.containing(now, period: .month, calendar: calendar)
        let prevMonthRange = currentMonthRange.shifted(by: -1, period: .month, calendar: calendar)
        let currentTotals = BalanceService.totals(of: transactions, in: currentMonthRange, currencyCode: currencyCode)
        let prevTotals = BalanceService.totals(of: transactions, in: prevMonthRange, currencyCode: currencyCode)

        var pacePercent: Int?
        if prevTotals.expense > 0 {
            let totalDays = max(1, calendar.range(of: .day, in: .month, for: currentMonthRange.start)?.count ?? 30)
            let elapsedDays: Int
            if currentMonthRange.contains(now) {
                elapsedDays = max(1, min(calendar.component(.day, from: now), totalDays))
            } else {
                elapsedDays = totalDays
            }
            let expectedSoFar = prevTotals.expense * Decimal(elapsedDays) / Decimal(totalDays)
            if expectedSoFar > 0 {
                var ratio = (currentTotals.expense * 100) / expectedSoFar
                var rounded = Decimal()
                NSDecimalRound(&rounded, &ratio, 0, .plain)
                pacePercent = NSDecimalNumber(decimal: rounded).intValue
            }
        }

        // 2. Runway in months (total liquid balance / trailing 3-month average monthly expense).
        let threeMonthsStart = calendar.date(byAdding: .month, value: -3, to: currentMonthRange.end) ?? prevMonthRange.start
        let trailingRange = DateRange(start: threeMonthsStart, end: currentMonthRange.end)
        let trailingExpense = BalanceService.totals(of: transactions, in: trailingRange, currencyCode: currencyCode).expense
        let avgMonthlyExpense = trailingExpense / 3
        let balance = BalanceService.totalBalance(of: accounts, currencyCode: currencyCode)

        var runway: Decimal?
        if avgMonthlyExpense > 0 && balance > 0 {
            var rawRunway = balance / avgMonthlyExpense
            var oneDecimal = Decimal()
            NSDecimalRound(&oneDecimal, &rawRunway, 1, .plain)
            runway = oneDecimal
        }

        // 3. Highest spending weekday & largest single expense inside `range`.
        var weekdayTotals: [Int: Decimal] = [:]
        var largestAmount: Decimal?
        var largestCategory: String?

        for tx in transactions where tx.type == .expense && !tx.isTransfer && range.contains(tx.date) {
            guard tx.account?.currencyCode == currencyCode else { continue }
            let weekday = calendar.component(.weekday, from: tx.date)
            weekdayTotals[weekday, default: .zero] += tx.amount
            if largestAmount == nil || tx.amount > (largestAmount ?? .zero) {
                largestAmount = tx.amount
                largestCategory = tx.category?.displayName ?? String(localized: "category.uncategorized")
            }
        }

        // Deterministic tie-breaking: earlier weekday index wins when totals are equal.
        let topWeekday = weekdayTotals.max { lhs, rhs in
            lhs.value != rhs.value ? lhs.value < rhs.value : lhs.key > rhs.key
        }?.key

        return FinancialHealthInsights(
            monthlyRecurringCommitment: recurringMonthly,
            spendingPacePercent: pacePercent,
            emergencyRunwayMonths: runway,
            highestSpendingWeekday: topWeekday,
            largestExpenseAmount: largestAmount,
            largestExpenseCategory: largestCategory
        )
    }
}

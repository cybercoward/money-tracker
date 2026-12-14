import Foundation
import Observation

struct ReportSummary {
    let income: Decimal
    let expense: Decimal
    /// Average expense per elapsed day in the period.
    let dailyAverageExpense: Decimal
    /// % change of expenses vs the previous period (nil when the previous period had none).
    let expenseChangePercent: Int?
    /// (income − expense) / income as a whole percent; nil when there was no income.
    let savingsRatePercent: Int?
    let topCategory: CategorySlice?

    var net: Decimal { income - expense }
}

@MainActor
@Observable
final class ReportsViewModel {
    var period: ReportPeriod = .month {
        didSet { if period != oldValue { offset = 0 } }
    }
    /// 0 = current period, -1 = previous, …
    var offset = 0

    var canGoForward: Bool { offset < 0 }

    func range(now: Date = Date(), calendar: Calendar = .current) -> DateRange {
        DateRange.containing(now, period: period, calendar: calendar)
            .shifted(by: offset, period: period, calendar: calendar)
    }

    private func previousRange(now: Date, calendar: Calendar) -> DateRange {
        range(now: now, calendar: calendar).shifted(by: -1, period: period, calendar: calendar)
    }

    /// Human-readable title of the visible period.
    func title(now: Date = Date(), calendar: Calendar = .current) -> String {
        let range = range(now: now, calendar: calendar)
        switch period {
        case .year:
            return range.start.formatted(.dateTime.year())
        case .month:
            return range.start.formatted(.dateTime.month(.wide).year())
        case .week:
            let last = calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.end
            return range.start.formatted(.dateTime.day().month(.abbreviated))
                + " – " + last.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }

    func trend(
        transactions: [MoneyTransaction],
        currencyCode: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [TrendPoint] {
        range(now: now, calendar: calendar).buckets(for: period, calendar: calendar).map { bucket in
            let totals = BalanceService.totals(of: transactions, in: bucket, currencyCode: currencyCode)
            return TrendPoint(id: bucket.start, date: bucket.start, income: totals.income, expense: totals.expense)
        }
    }

    func breakdown(
        transactions: [MoneyTransaction],
        currencyCode: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [CategorySlice] {
        CategorySlice.make(from: BalanceService.expenseBreakdown(
            of: transactions, in: range(now: now, calendar: calendar), currencyCode: currencyCode
        ))
    }

    func summary(
        transactions: [MoneyTransaction],
        currencyCode: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ReportSummary {
        let current = range(now: now, calendar: calendar)
        let totals = BalanceService.totals(of: transactions, in: current, currencyCode: currencyCode)
        let previous = BalanceService.totals(
            of: transactions, in: previousRange(now: now, calendar: calendar), currencyCode: currencyCode
        )

        // Days that have elapsed in the period (a running month is not divided by 30).
        let effectiveEnd = min(current.end, max(now, current.start))
        let elapsed = calendar.dateComponents([.day], from: current.start, to: effectiveEnd).day ?? 1
        let days = max(1, current.contains(now) ? elapsed + 1 : elapsed)

        var change: Int?
        if previous.expense > 0 {
            change = wholePercent((totals.expense - previous.expense) / previous.expense * 100)
        }
        var savings: Int?
        if totals.income > 0 {
            savings = wholePercent((totals.income - totals.expense) / totals.income * 100)
        }
        return ReportSummary(
            income: totals.income,
            expense: totals.expense,
            dailyAverageExpense: totals.expense / Decimal(days),
            expenseChangePercent: change,
            savingsRatePercent: savings,
            topCategory: breakdown(transactions: transactions, currencyCode: currencyCode, now: now, calendar: calendar).first
        )
    }

    private func wholePercent(_ value: Decimal) -> Int {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, 0, .plain)
        return NSDecimalNumber(decimal: output).intValue
    }
}

import Foundation
import Observation

struct DashboardSnapshot {
    let balance: Decimal
    let income: Decimal
    let expense: Decimal
    let recent: [MoneyTransaction]
    let slices: [CategorySlice]
    /// Accounts whose currency differs from the default (excluded from `balance`; no FX).
    let hasOtherCurrencies: Bool

    var net: Decimal { income - expense }
}

/// Derives everything the dashboard shows from the live `@Query` arrays.
@MainActor
@Observable
final class DashboardViewModel {
    /// Month offset from the current month (0 = this month, -1 = last month).
    var monthOffset = 0

    var canGoForward: Bool { monthOffset < 0 }

    func range(now: Date = Date(), calendar: Calendar = .current) -> DateRange {
        DateRange.containing(now, period: .month, calendar: calendar)
            .shifted(by: monthOffset, period: .month, calendar: calendar)
    }

    func snapshot(
        accounts: [Account],
        transactions: [MoneyTransaction],
        currencyCode: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DashboardSnapshot {
        let range = range(now: now, calendar: calendar)
        let totals = BalanceService.totals(of: transactions, in: range, currencyCode: currencyCode)
        let breakdown = BalanceService.expenseBreakdown(of: transactions, in: range, currencyCode: currencyCode)
        let recent = Array(transactions.sorted { $0.date > $1.date }.prefix(5))
        return DashboardSnapshot(
            balance: BalanceService.totalBalance(of: accounts, currencyCode: currencyCode),
            income: totals.income,
            expense: totals.expense,
            recent: recent,
            slices: CategorySlice.make(from: breakdown),
            hasOtherCurrencies: accounts.contains { !$0.isArchived && $0.currencyCode != currencyCode }
        )
    }
}

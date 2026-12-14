import Foundation

/// Pure balance maths. Balances are derived, never stored, so they cannot drift.
enum BalanceService {
    /// opening + Σ income − Σ expense
    static func balance(of account: Account) -> Decimal {
        account.openingBalance + (account.transactions ?? []).reduce(Decimal.zero) { $0 + $1.signedAmount }
    }

    /// Sum of balances for accounts using `currencyCode`. Accounts in other currencies are
    /// excluded because the app performs no FX conversion.
    static func totalBalance(of accounts: [Account], currencyCode: String) -> Decimal {
        accounts
            .filter { !$0.isArchived && $0.currencyCode == currencyCode }
            .reduce(Decimal.zero) { $0 + balance(of: $1) }
    }

    static func totals(
        of transactions: [MoneyTransaction],
        in range: DateRange,
        currencyCode: String? = nil
    ) -> (income: Decimal, expense: Decimal) {
        var income = Decimal.zero
        var expense = Decimal.zero
        for tx in transactions where !tx.isTransfer && range.contains(tx.date) {
            if let currencyCode, tx.account?.currencyCode != currencyCode { continue }
            switch tx.type {
            case .income: income += tx.amount
            case .expense: expense += tx.amount
            }
        }
        return (income, expense)
    }

    /// Expense totals grouped by category within a range, largest first.
    static func expenseBreakdown(
        of transactions: [MoneyTransaction],
        in range: DateRange,
        currencyCode: String? = nil
    ) -> [(category: Category?, total: Decimal)] {
        var buckets: [UUID?: (Category?, Decimal)] = [:]
        for tx in transactions where tx.type == .expense && !tx.isTransfer && range.contains(tx.date) {
            if let currencyCode, tx.account?.currencyCode != currencyCode { continue }
            let key = tx.category?.id
            let current = buckets[key]?.1 ?? 0
            buckets[key] = (tx.category, current + tx.amount)
        }
        return buckets.values
            .map { (category: $0.0, total: $0.1) }
            .sorted { $0.total > $1.total }
    }
}

import Foundation
import Observation
import SwiftData

/// Search / filter criteria for the transaction list.
struct TransactionFilter: Equatable {
    var text = ""
    var startDate: Date?
    var endDate: Date?          // inclusive day
    var type: TransactionType?
    var categoryIDs: Set<UUID> = []
    var accountIDs: Set<UUID> = []
    var minAmount: Decimal?
    var maxAmount: Decimal?

    /// True when any criterion besides free text is set (drives the filter badge).
    var hasAdvancedFilters: Bool {
        startDate != nil || endDate != nil || type != nil || !categoryIDs.isEmpty
            || !accountIDs.isEmpty || minAmount != nil || maxAmount != nil
    }

    var isActive: Bool { hasAdvancedFilters || !text.trimmingCharacters(in: .whitespaces).isEmpty }

    func matches(_ tx: MoneyTransaction, calendar: Calendar = .current) -> Bool {
        if let type, tx.type != type { return false }
        if !categoryIDs.isEmpty, !categoryIDs.contains(where: { $0 == tx.category?.id }) { return false }
        if !accountIDs.isEmpty, !accountIDs.contains(where: { $0 == tx.account?.id }) { return false }
        if let minAmount, tx.amount < minAmount { return false }
        if let maxAmount, tx.amount > maxAmount { return false }
        if let startDate, tx.date < calendar.startOfDay(for: startDate) { return false }
        if let endDate,
           let exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)),
           tx.date >= exclusiveEnd { return false }

        let query = text.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let haystacks = [tx.note, tx.category?.displayName ?? "", tx.account?.name ?? ""]
            guard haystacks.contains(where: { $0.localizedStandardContains(query) }) else { return false }
        }
        return true
    }
}

struct TransactionDayGroup: Identifiable {
    let day: Date
    let items: [MoneyTransaction]
    var id: Date { day }
    /// Net of the day (income − expense) for the section header.
    var net: Decimal { items.reduce(Decimal.zero) { $0 + $1.signedAmount } }
}

@MainActor
@Observable
final class TransactionListViewModel {
    var filter = TransactionFilter()
    var errorMessage: String?

    func filtered(_ all: [MoneyTransaction]) -> [MoneyTransaction] {
        guard filter.isActive else { return all }
        return all.filter { filter.matches($0) }
    }

    /// Newest day first; within a day newest first.
    func grouped(_ all: [MoneyTransaction], calendar: Calendar = .current) -> [TransactionDayGroup] {
        let visible = filtered(all)
        let buckets = Dictionary(grouping: visible) { calendar.startOfDay(for: $0.date) }
        return buckets
            .map { TransactionDayGroup(day: $0.key, items: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    func resetFilters() {
        filter = TransactionFilter()
    }

    func delete(_ transaction: MoneyTransaction, in context: ModelContext) -> Bool {
        do {
            try TransferService.deleteTransactionOrPair(transaction, in: context)
            return true
        } catch {
            context.rollback()
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }
}

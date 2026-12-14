import Foundation
import Observation
import SwiftData

enum BudgetFormError: LocalizedError {
    case categoryRequired
    case duplicate

    var errorDescription: String? {
        switch self {
        case .categoryRequired: String(localized: "budget.error.categoryRequired")
        case .duplicate: String(localized: "budget.error.duplicate")
        }
    }
}

@MainActor
@Observable
final class BudgetViewModel {
    var errorMessage: String?

    /// Creates or updates a budget. At most one budget per category per month.
    func save(
        existing: Budget?,
        category: Category?,
        limitText: String,
        year: Int,
        month: Int,
        currencyCode: String,
        allBudgets: [Budget],
        in context: ModelContext
    ) -> Bool {
        do {
            guard let category else { throw BudgetFormError.categoryRequired }
            let formatter = CurrencyFormatter(currencyCode: currencyCode)
            let limit = try InputValidator.validateAmount(formatter.parse(limitText), currencyCode: currencyCode)

            let clash = allBudgets.contains {
                $0.category?.id == category.id && $0.year == year && $0.month == month
                    && $0.id != existing?.id
            }
            guard !clash else { throw BudgetFormError.duplicate }

            if let existing {
                if existing.limit != limit { existing.resetNotifications() }
                existing.limit = limit
                existing.category = category
            } else {
                context.insert(Budget(category: category, limit: limit, year: year, month: month))
            }
            try context.save()
            errorMessage = nil
            return true
        } catch {
            if !(error is ValidationError || error is BudgetFormError) { context.rollback() }
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    func delete(_ budget: Budget, in context: ModelContext) -> Bool {
        context.delete(budget)
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    /// Copies last month's budgets into the target month, skipping categories that already
    /// have one. Returns how many were created.
    @discardableResult
    func copyPreviousMonth(
        toYear year: Int,
        month: Int,
        allBudgets: [Budget],
        in context: ModelContext,
        calendar: Calendar = .current
    ) -> Int {
        let target = DateRange.month(year: year, month: month, calendar: calendar)
        let previousStart = calendar.date(byAdding: .month, value: -1, to: target.start) ?? target.start
        let (prevYear, prevMonth) = calendar.yearAndMonth(of: previousStart)

        let existingIDs = Set(
            allBudgets.filter { $0.year == year && $0.month == month }.compactMap { $0.category?.id }
        )
        var created = 0
        for budget in allBudgets where budget.year == prevYear && budget.month == prevMonth {
            guard let category = budget.category, !existingIDs.contains(category.id) else { continue }
            context.insert(Budget(category: category, limit: budget.limit, year: year, month: month))
            created += 1
        }
        guard created > 0 else { return 0 }
        do {
            try context.save()
            return created
        } catch {
            context.rollback()
            errorMessage = ErrorMessage.text(for: error)
            return 0
        }
    }
}

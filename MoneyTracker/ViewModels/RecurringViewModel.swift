import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class RecurringViewModel {
    var errorMessage: String?

    func save(
        existing: RecurringRule?,
        amountText: String,
        type: TransactionType,
        frequency: Frequency,
        startDate: Date,
        endDate: Date?,
        note: String,
        account: Account?,
        category: Category?,
        in context: ModelContext
    ) -> Bool {
        do {
            guard let account else { throw FormError.accountRequired }
            guard let category else { throw FormError.categoryRequired }
            let formatter = CurrencyFormatter(currencyCode: account.currencyCode)
            let amount = try InputValidator.validateAmount(formatter.parse(amountText), currencyCode: account.currencyCode)
            let cleanNote = try InputValidator.validateNote(note)
            try InputValidator.validateDates(start: startDate, end: endDate)

            if let existing {
                let scheduleChanged = existing.frequency != frequency || existing.startDate != startDate
                existing.amount = amount
                existing.type = type
                existing.frequency = frequency
                existing.startDate = startDate
                existing.endDate = endDate
                existing.note = cleanNote
                existing.account = account
                existing.category = category
                if scheduleChanged {
                    // Restart the schedule from the new start date; the generator's
                    // per-day duplicate check prevents re-posting days that already exist.
                    existing.generatedCount = 0
                }
                existing.isActive = true
            } else {
                context.insert(RecurringRule(
                    amount: amount, type: type, frequency: frequency, startDate: startDate,
                    endDate: endDate, note: cleanNote, account: account, category: category
                ))
            }
            try context.save()
            errorMessage = nil
            return true
        } catch {
            if !(error is ValidationError || error is FormError) { context.rollback() }
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    func setActive(_ rule: RecurringRule, _ active: Bool, in context: ModelContext) {
        rule.isActive = active
        try? context.save()
    }

    /// Deleting a rule keeps the transactions it already generated.
    func delete(_ rule: RecurringRule, in context: ModelContext) -> Bool {
        context.delete(rule)
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }
}

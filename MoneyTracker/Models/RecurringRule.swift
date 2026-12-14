import Foundation
import SwiftData

/// Template that produces transactions on a schedule (rent, subscriptions).
///
/// Occurrence dates are always computed from `startDate + n * frequency`, never by
/// repeatedly adding to the previous date. That avoids "day drift" (Jan 31 → Feb 28 →
/// Mar 28 …); a monthly rule starting on the 31st lands on the last day of short months
/// and returns to the 31st afterwards.
@Model
final class RecurringRule {
    var id: UUID = UUID()
    var amount: Decimal = 0
    var typeRaw: String = TransactionType.expense.rawValue
    var frequencyRaw: String = Frequency.monthly.rawValue
    var startDate: Date = Date()
    var endDate: Date?
    var note: String = ""
    var isActive: Bool = true
    /// Number of occurrences already generated (index of the next one to generate).
    var generatedCount: Int = 0
    var createdAt: Date = Date()

    var account: Account?
    var category: Category?

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var frequency: Frequency {
        get { Frequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    /// Date of the occurrence with the given zero-based index.
    func occurrenceDate(at index: Int, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: frequency.calendarComponent, value: index, to: startDate) ?? startDate
    }

    /// Next date that has not been generated yet, or nil when the rule has ended.
    /// Compares calendar days so `DatePicker` time-of-day differences never skip the final day.
    func nextDueDate(calendar: Calendar = .current) -> Date? {
        let next = occurrenceDate(at: generatedCount, calendar: calendar)
        if let endDate, calendar.startOfDay(for: next) > calendar.startOfDay(for: endDate) {
            return nil
        }
        return next
    }

    init(
        amount: Decimal,
        type: TransactionType,
        frequency: Frequency,
        startDate: Date,
        endDate: Date? = nil,
        note: String = "",
        account: Account? = nil,
        category: Category? = nil
    ) {
        self.id = UUID()
        self.amount = amount
        self.typeRaw = type.rawValue
        self.frequencyRaw = frequency.rawValue
        self.startDate = startDate
        self.endDate = endDate
        self.note = note
        self.account = account
        self.category = category
        self.isActive = true
        self.generatedCount = 0
        self.createdAt = Date()
    }
}

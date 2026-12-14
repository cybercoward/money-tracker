import Foundation
import SwiftData

/// Generates due transactions from recurring rules.
///
/// Because the database is unreadable while the device is locked (file protection
/// `complete`), generation cannot run in the background. It runs on launch and whenever the
/// app becomes active, catching up on every occurrence missed in between.
///
/// Data-integrity guards:
/// - Idempotent: an occurrence whose day already has a transaction for that rule is skipped
///   (protects against double posting, e.g. after iCloud merges).
/// - Capped at `maxPerRun` occurrences per rule so a bad start date cannot flood the store.
enum RecurringService {
    static let maxPerRun = 1_000

    @MainActor
    @discardableResult
    static func generateDue(
        in context: ModelContext,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> Int {
        let rules = try context.fetch(
            FetchDescriptor<RecurringRule>(predicate: #Predicate { $0.isActive == true })
        )
        var created = 0

        for rule in rules {
            guard rule.account != nil else { continue }
            let ruleID = rule.id
            let existing = try context.fetch(
                FetchDescriptor<MoneyTransaction>(predicate: #Predicate { $0.recurringRuleID == ruleID })
            )
            var postedDays = Set(existing.map { calendar.startOfDay(for: $0.date) })

            let today = calendar.startOfDay(for: now)
            var iterations = 0
            while iterations < maxPerRun {
                guard let due = rule.nextDueDate(calendar: calendar) else {
                    rule.isActive = false // end date passed; rule is finished
                    break
                }
                let day = calendar.startOfDay(for: due)
                guard day <= today else { break }

                if !postedDays.contains(day) {
                    context.insert(
                        MoneyTransaction(
                            amount: rule.amount,
                            type: rule.type,
                            date: due,
                            note: rule.note,
                            account: rule.account,
                            category: rule.category,
                            recurringRuleID: rule.id
                        )
                    )
                    postedDays.insert(day)
                    created += 1
                }
                rule.generatedCount += 1
                iterations += 1
            }
        }

        if context.hasChanges {
            try context.save()
        }
        return created
    }
}

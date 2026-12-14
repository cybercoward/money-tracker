import XCTest
import SwiftData
@testable import MoneyTracker

@MainActor
final class RecurringServiceTests: XCTestCase {
    private var container: ModelContainer!

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    // MARK: Helpers

    private func makeContext() throws -> ModelContext {
        container = try PersistenceController.makeContainer(inMemory: true)
        return container.mainContext
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        return calendar.date(from: comps)!
    }

    private func ymd(_ date: Date) -> [Int] {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return [comps.year!, comps.month!, comps.day!]
    }

    private func makeAccount(in context: ModelContext) -> Account {
        let account = Account(name: "Cash", currencyCode: "IDR")
        context.insert(account)
        return account
    }

    private func transactions(for rule: RecurringRule, in context: ModelContext) throws -> [MoneyTransaction] {
        let ruleID = rule.id
        let all = try context.fetch(
            FetchDescriptor<MoneyTransaction>(predicate: #Predicate { $0.recurringRuleID == ruleID })
        )
        return all.sorted { $0.date < $1.date }
    }

    // MARK: Occurrence dates

    func testMonthlyRuleFromThe31stDoesNotDrift() {
        let rule = RecurringRule(amount: 100, type: .expense, frequency: .monthly, startDate: date(2025, 1, 31))
        let expected: [[Int]] = [
            [2025, 1, 31], [2025, 2, 28], [2025, 3, 31], [2025, 4, 30],
            [2025, 5, 31], [2025, 6, 30], [2025, 7, 31]
        ]
        let actual = (0..<expected.count).map { ymd(rule.occurrenceDate(at: $0, calendar: calendar)) }
        XCTAssertEqual(actual, expected)
    }

    func testMonthlyRuleFromThe31stDoesNotDriftWhenGenerated() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 100, type: .expense, frequency: .monthly,
                                 startDate: date(2025, 1, 31), account: account)
        context.insert(rule)

        let created = try RecurringService.generateDue(in: context, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(created, 5)

        let days = try transactions(for: rule, in: context).map { ymd($0.date) }
        XCTAssertEqual(days, [[2025, 1, 31], [2025, 2, 28], [2025, 3, 31], [2025, 4, 30], [2025, 5, 31]])
        XCTAssertEqual(rule.generatedCount, 5)
    }

    func testLeapYearFebruary() {
        let rule = RecurringRule(amount: 1, type: .expense, frequency: .monthly, startDate: date(2024, 1, 31))
        XCTAssertEqual(ymd(rule.occurrenceDate(at: 1, calendar: calendar)), [2024, 2, 29])
        XCTAssertEqual(ymd(rule.occurrenceDate(at: 2, calendar: calendar)), [2024, 3, 31])
    }

    func testWeeklyAndDailyOccurrences() {
        let weekly = RecurringRule(amount: 1, type: .expense, frequency: .weekly, startDate: date(2025, 3, 3))
        XCTAssertEqual(ymd(weekly.occurrenceDate(at: 2, calendar: calendar)), [2025, 3, 17])
        let daily = RecurringRule(amount: 1, type: .expense, frequency: .daily, startDate: date(2025, 2, 27))
        XCTAssertEqual(ymd(daily.occurrenceDate(at: 3, calendar: calendar)), [2025, 3, 2])
    }

    // MARK: Catch-up

    func testCatchUpCreatesEveryMissedOccurrence() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 50, type: .expense, frequency: .daily,
                                 startDate: date(2025, 1, 1), note: "coffee", account: account)
        context.insert(rule)

        // Jan 1 … Jan 10 (inclusive) are due at noon on Jan 10.
        let created = try RecurringService.generateDue(in: context, now: date(2025, 1, 10, 12), calendar: calendar)
        XCTAssertEqual(created, 10)
        XCTAssertEqual(rule.generatedCount, 10)

        let generated = try transactions(for: rule, in: context)
        XCTAssertEqual(generated.count, 10)
        XCTAssertTrue(generated.allSatisfy { $0.amount == 50 && $0.type == .expense && $0.note == "coffee" })
        XCTAssertTrue(generated.allSatisfy { $0.account?.id == account.id })
        XCTAssertEqual(ymd(generated[0].date), [2025, 1, 1])
        XCTAssertEqual(ymd(generated[9].date), [2025, 1, 10])
    }

    func testGeneratedTransactionsCopyTypeAndCategory() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let category = Category(name: "Salary", symbolName: "tag.fill", colorHex: "#8E8E93", kind: .income)
        context.insert(category)
        let rule = RecurringRule(amount: 1000, type: .income, frequency: .monthly,
                                 startDate: date(2025, 1, 25), account: account, category: category)
        context.insert(rule)

        XCTAssertEqual(try RecurringService.generateDue(in: context, now: date(2025, 2, 26), calendar: calendar), 2)
        let generated = try transactions(for: rule, in: context)
        XCTAssertTrue(generated.allSatisfy { $0.type == .income && $0.category?.id == category.id })
    }

    func testFutureRuleGeneratesNothingAndStaysActive() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 10, type: .expense, frequency: .monthly,
                                 startDate: date(2025, 6, 1), account: account)
        context.insert(rule)

        XCTAssertEqual(try RecurringService.generateDue(in: context, now: date(2025, 5, 31), calendar: calendar), 0)
        XCTAssertTrue(rule.isActive)
        XCTAssertEqual(rule.generatedCount, 0)
        XCTAssertEqual(try transactions(for: rule, in: context).count, 0)
    }

    func testRuleWithoutAccountIsSkipped() throws {
        let context = try makeContext()
        let rule = RecurringRule(amount: 10, type: .expense, frequency: .daily, startDate: date(2025, 1, 1))
        context.insert(rule)

        XCTAssertEqual(try RecurringService.generateDue(in: context, now: date(2025, 1, 5), calendar: calendar), 0)
        XCTAssertEqual(rule.generatedCount, 0)
    }

    func testInactiveRuleIsIgnored() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 10, type: .expense, frequency: .daily,
                                 startDate: date(2025, 1, 1), account: account)
        rule.isActive = false
        context.insert(rule)

        XCTAssertEqual(try RecurringService.generateDue(in: context, now: date(2025, 1, 5), calendar: calendar), 0)
    }

    // MARK: Idempotency

    func testSecondRunIsIdempotent() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 100, type: .expense, frequency: .monthly,
                                 startDate: date(2025, 1, 31), account: account)
        context.insert(rule)
        let now = date(2025, 6, 1)

        XCTAssertEqual(try RecurringService.generateDue(in: context, now: now, calendar: calendar), 5)
        XCTAssertEqual(try RecurringService.generateDue(in: context, now: now, calendar: calendar), 0)
        XCTAssertEqual(try transactions(for: rule, in: context).count, 5)
        XCTAssertEqual(rule.generatedCount, 5)

        // A later run only adds the newly due occurrence (June 30).
        XCTAssertEqual(try RecurringService.generateDue(in: context, now: date(2025, 7, 1), calendar: calendar), 1)
        let days = try transactions(for: rule, in: context).map { ymd($0.date) }
        XCTAssertEqual(days.last, [2025, 6, 30])
        XCTAssertEqual(days.count, 6)
    }

    func testExistingTransactionForTheSameDayIsNotDuplicated() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 100, type: .expense, frequency: .monthly,
                                 startDate: date(2025, 1, 31), account: account)
        context.insert(rule)
        // Simulates an occurrence that already exists (e.g. merged from another device).
        context.insert(MoneyTransaction(amount: 100, type: .expense, date: date(2025, 1, 31), account: account,
                                        recurringRuleID: rule.id))
        try context.save()

        let created = try RecurringService.generateDue(in: context, now: date(2025, 3, 1), calendar: calendar)
        XCTAssertEqual(created, 1) // only Feb 28 is new
        XCTAssertEqual(rule.generatedCount, 2)
        XCTAssertEqual(try transactions(for: rule, in: context).count, 2)
    }

    // MARK: End date

    func testEndDateDeactivatesRule() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 100, type: .expense, frequency: .monthly,
                                 startDate: date(2025, 1, 15), endDate: date(2025, 3, 20), account: account)
        context.insert(rule)

        let created = try RecurringService.generateDue(in: context, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(created, 3) // Jan 15, Feb 15, Mar 15
        XCTAssertFalse(rule.isActive)
        XCTAssertNil(rule.nextDueDate(calendar: calendar))

        let days = try transactions(for: rule, in: context).map { ymd($0.date) }
        XCTAssertEqual(days, [[2025, 1, 15], [2025, 2, 15], [2025, 3, 15]])

        // Deactivated rules are not touched again.
        XCTAssertEqual(try RecurringService.generateDue(in: context, now: date(2026, 1, 1), calendar: calendar), 0)
    }

    func testRuleStaysActiveWhileEndDateIsNotYetPassed() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 100, type: .expense, frequency: .monthly,
                                 startDate: date(2025, 1, 15), endDate: date(2025, 12, 31), account: account)
        context.insert(rule)

        XCTAssertEqual(try RecurringService.generateDue(in: context, now: date(2025, 2, 20), calendar: calendar), 2)
        XCTAssertTrue(rule.isActive)
        XCTAssertEqual(ymd(try XCTUnwrap(rule.nextDueDate(calendar: calendar))), [2025, 3, 15])
    }

    // MARK: Cap

    func testPerRunCapLimitsGeneration() throws {
        let context = try makeContext()
        let account = makeAccount(in: context)
        let rule = RecurringRule(amount: 1, type: .expense, frequency: .daily,
                                 startDate: date(2000, 1, 1), account: account)
        context.insert(rule)

        let created = try RecurringService.generateDue(in: context, now: date(2025, 1, 1), calendar: calendar)
        XCTAssertEqual(created, RecurringService.maxPerRun)
        XCTAssertEqual(rule.generatedCount, RecurringService.maxPerRun)
    }
}

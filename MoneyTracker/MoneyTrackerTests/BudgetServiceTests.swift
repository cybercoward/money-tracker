import XCTest
import SwiftData
@testable import MoneyTracker

@MainActor
final class BudgetServiceTests: XCTestCase {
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

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        return calendar.date(from: comps)!
    }

    private func dec(_ text: String) -> Decimal {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
    }

    private func makeCategory(_ name: String, in context: ModelContext, kind: TransactionType = .expense) -> Category {
        let category = Category(name: name, symbolName: "tag.fill", colorHex: "#8E8E93", kind: kind)
        context.insert(category)
        return category
    }

    @discardableResult
    private func makeTx(
        _ amount: String,
        type: TransactionType = .expense,
        on day: Date,
        category: Category?,
        in context: ModelContext
    ) -> MoneyTransaction {
        let tx = MoneyTransaction(amount: dec(amount), type: type, date: day, category: category)
        context.insert(tx)
        return tx
    }

    private func marchRange() -> DateRange {
        DateRange.month(year: 2025, month: 3, calendar: calendar)
    }

    // MARK: Status thresholds

    func testStatusThresholdsAroundEightyAndHundredPercent() {
        let limit = dec("100")
        XCTAssertEqual(BudgetService.status(spent: dec("0"), limit: limit), .safe)
        XCTAssertEqual(BudgetService.status(spent: dec("79.99"), limit: limit), .safe)
        XCTAssertEqual(BudgetService.status(spent: dec("80"), limit: limit), .warning)
        XCTAssertEqual(BudgetService.status(spent: dec("99.99"), limit: limit), .warning)
        XCTAssertEqual(BudgetService.status(spent: dec("100"), limit: limit), .exceeded)
        XCTAssertEqual(BudgetService.status(spent: dec("100.01"), limit: limit), .exceeded)
    }

    func testStatusThresholdsAreExactForAwkwardLimits() {
        // 80 % of 1_234_567 is 987_653.6
        let limit = dec("1234567")
        XCTAssertEqual(BudgetService.status(spent: dec("987653.5"), limit: limit), .safe)
        XCTAssertEqual(BudgetService.status(spent: dec("987653.6"), limit: limit), .warning)
        XCTAssertEqual(BudgetService.status(spent: dec("1234566.99"), limit: limit), .warning)
        XCTAssertEqual(BudgetService.status(spent: dec("1234567"), limit: limit), .exceeded)
    }

    func testStatusOrdering() {
        XCTAssertLessThan(BudgetStatus.safe, BudgetStatus.warning)
        XCTAssertLessThan(BudgetStatus.warning, BudgetStatus.exceeded)
    }

    func testZeroLimitIsSafeAndDoesNotDivideByZero() {
        XCTAssertEqual(BudgetService.status(spent: dec("500"), limit: 0), .safe)
        XCTAssertEqual(BudgetService.status(spent: 0, limit: 0), .safe)

        let progress = BudgetProgress(id: UUID(), limit: 0, spent: dec("500"), status: .safe)
        XCTAssertEqual(progress.percent, 0)
        XCTAssertEqual(progress.fraction, 0)
        XCTAssertEqual(progress.remaining, dec("-500"))
    }

    func testNegativeLimitIsSafe() {
        XCTAssertEqual(BudgetService.status(spent: dec("10"), limit: dec("-5")), .safe)
    }

    // MARK: Percent

    func testPercentRoundsDown() {
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: dec("79.99"), status: .safe).percent, 79)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: dec("80"), status: .warning).percent, 80)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: dec("99.99"), status: .warning).percent, 99)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: dec("100"), status: .exceeded).percent, 100)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 3, spent: 1, status: .safe).percent, 33)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 3, spent: 2, status: .safe).percent, 66)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: dec("250"), status: .exceeded).percent, 250)
    }

    func testFractionIsClampedToUnitInterval() {
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: 50, status: .safe).fraction, 0.5, accuracy: 0.0001)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: 250, status: .exceeded).fraction, 1, accuracy: 0.0001)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: 0, status: .safe).fraction, 0, accuracy: 0.0001)
    }

    func testRemaining() {
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: 30, status: .safe).remaining, 70)
        XCTAssertEqual(BudgetProgress(id: UUID(), limit: 100, spent: 130, status: .exceeded).remaining, -30)
    }

    // MARK: spent()

    func testSpentFiltersByTypeAndCategory() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let transport = makeCategory("Transport", in: context)
        let day = date(2025, 3, 10)

        let transactions = [
            makeTx("100", on: day, category: food, in: context),
            makeTx("50.5", on: day, category: food, in: context),
            makeTx("999", type: .income, on: day, category: food, in: context),
            makeTx("70", on: day, category: transport, in: context),
            makeTx("5", on: day, category: nil, in: context)
        ]

        let foodSpent = BudgetService.spent(categoryID: food.id, in: marchRange(), transactions: transactions)
        XCTAssertEqual(foodSpent, dec("150.5"))

        let transportSpent = BudgetService.spent(categoryID: transport.id, in: marchRange(), transactions: transactions)
        XCTAssertEqual(transportSpent, 70)
    }

    func testSpentWithNilCategoryIDIsZero() throws {
        let context = try makeContext()
        let tx = makeTx("100", on: date(2025, 3, 10), category: nil, in: context)
        XCTAssertEqual(BudgetService.spent(categoryID: nil, in: marchRange(), transactions: [tx]), 0)
    }

    func testSpentRespectsHalfOpenMonthBoundaries() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)

        let transactions = [
            makeTx("1", on: date(2025, 2, 28, 23, 59, 59), category: food, in: context),  // before: excluded
            makeTx("10", on: date(2025, 3, 1, 0, 0, 0), category: food, in: context),     // start: included
            makeTx("100", on: date(2025, 3, 31, 23, 59, 59), category: food, in: context), // last second: included
            makeTx("1000", on: date(2025, 4, 1, 0, 0, 0), category: food, in: context)    // end (exclusive): excluded
        ]

        let range = marchRange()
        XCTAssertEqual(range.start, date(2025, 3, 1, 0, 0, 0))
        XCTAssertEqual(range.end, date(2025, 4, 1, 0, 0, 0))
        XCTAssertEqual(BudgetService.spent(categoryID: food.id, in: range, transactions: transactions), 110)
    }

    // MARK: progress

    func testProgressUsesBudgetMonthAndCategory() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let budget = Budget(category: food, limit: 1000, year: 2025, month: 3)
        context.insert(budget)
        let transactions = [
            makeTx("800", on: date(2025, 3, 5), category: food, in: context),
            makeTx("500", on: date(2025, 4, 5), category: food, in: context)
        ]

        let progress = BudgetService.progress(for: budget, transactions: transactions, calendar: calendar)
        XCTAssertEqual(progress.spent, 800)
        XCTAssertEqual(progress.limit, 1000)
        XCTAssertEqual(progress.status, .warning)
        XCTAssertEqual(progress.percent, 80)
        XCTAssertEqual(progress.id, budget.id)
    }

    // MARK: collectAlerts

    func testWarningAlertFiresOncePerThreshold() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let budget = Budget(category: food, limit: 1000, year: 2025, month: 3)
        context.insert(budget)
        let tx = makeTx("850", on: date(2025, 3, 5), category: food, in: context)

        let first = BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar)
        XCTAssertEqual(first, [BudgetAlert(budgetID: budget.id, categoryName: "Food", level: .warning, percent: 85)])
        XCTAssertTrue(budget.notified80)
        XCTAssertFalse(budget.notified100)

        let second = BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar)
        XCTAssertTrue(second.isEmpty)
    }

    func testExceededAlertFiresOnceAfterWarning() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let budget = Budget(category: food, limit: 1000, year: 2025, month: 3)
        context.insert(budget)
        let tx = makeTx("850", on: date(2025, 3, 5), category: food, in: context)

        XCTAssertEqual(BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar).count, 1)

        tx.amount = dec("1000")
        let exceeded = BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar)
        XCTAssertEqual(exceeded, [BudgetAlert(budgetID: budget.id, categoryName: "Food", level: .exceeded, percent: 100)])
        XCTAssertTrue(budget.notified80)
        XCTAssertTrue(budget.notified100)

        XCTAssertTrue(BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar).isEmpty)
    }

    func testJumpingStraightToHundredPercentGivesSingleAlert() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let budget = Budget(category: food, limit: 1000, year: 2025, month: 3)
        context.insert(budget)
        let tx = makeTx("1500", on: date(2025, 3, 5), category: food, in: context)

        let alerts = BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.level, .exceeded)
        XCTAssertEqual(alerts.first?.percent, 150)
        XCTAssertTrue(budget.notified80)
        XCTAssertTrue(budget.notified100)

        // Dropping to the warning band afterwards must not re-fire the 80 % alert.
        tx.amount = dec("900")
        XCTAssertTrue(BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar).isEmpty)
        XCTAssertTrue(budget.notified80)
        XCTAssertFalse(budget.notified100)
    }

    func testFlagsResetWhenSpendDropsSoAlertCanFireAgain() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let budget = Budget(category: food, limit: 1000, year: 2025, month: 3)
        context.insert(budget)
        let tx = makeTx("900", on: date(2025, 3, 5), category: food, in: context)

        XCTAssertEqual(BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar).count, 1)

        tx.amount = dec("100")
        XCTAssertTrue(BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar).isEmpty)
        XCTAssertFalse(budget.notified80)
        XCTAssertFalse(budget.notified100)

        tx.amount = dec("900")
        let again = BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar)
        XCTAssertEqual(again.count, 1)
        XCTAssertEqual(again.first?.level, .warning)
    }

    func testNoAlertBelowEightyPercent() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let budget = Budget(category: food, limit: 100, year: 2025, month: 3)
        context.insert(budget)
        let tx = makeTx("79.99", on: date(2025, 3, 5), category: food, in: context)

        XCTAssertTrue(BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar).isEmpty)
        XCTAssertFalse(budget.notified80)
        XCTAssertFalse(budget.notified100)
    }

    func testZeroLimitBudgetNeverAlerts() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let budget = Budget(category: food, limit: 0, year: 2025, month: 3)
        context.insert(budget)
        let tx = makeTx("5000", on: date(2025, 3, 5), category: food, in: context)

        XCTAssertTrue(BudgetService.collectAlerts(budgets: [budget], transactions: [tx], calendar: calendar).isEmpty)
        XCTAssertFalse(budget.notified80)
        XCTAssertFalse(budget.notified100)
    }

    func testResetNotificationsClearsFlags() {
        let budget = Budget(category: nil, limit: 100, year: 2025, month: 3)
        budget.notified80 = true
        budget.notified100 = true
        budget.resetNotifications()
        XCTAssertFalse(budget.notified80)
        XCTAssertFalse(budget.notified100)
    }

    func testAlertsAreEvaluatedPerBudget() throws {
        let context = try makeContext()
        let food = makeCategory("Food", in: context)
        let transport = makeCategory("Transport", in: context)
        let foodBudget = Budget(category: food, limit: 100, year: 2025, month: 3)
        let transportBudget = Budget(category: transport, limit: 100, year: 2025, month: 3)
        context.insert(foodBudget)
        context.insert(transportBudget)
        let transactions = [
            makeTx("85", on: date(2025, 3, 5), category: food, in: context),
            makeTx("10", on: date(2025, 3, 5), category: transport, in: context)
        ]

        let alerts = BudgetService.collectAlerts(
            budgets: [foodBudget, transportBudget],
            transactions: transactions,
            calendar: calendar
        )
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.budgetID, foodBudget.id)
    }

    func testMultiCurrencyTransactionsDoNotContaminateBudgetProgressAndAlerts() throws {
        let context = try makeContext()
        let idrAccount = Account(name: "IDR Wallet", currencyCode: "IDR")
        let usdAccount = Account(name: "USD Wallet", currencyCode: "USD")
        context.insert(idrAccount)
        context.insert(usdAccount)

        let food = makeCategory("Food", in: context)
        let budget = Budget(category: food, limit: 1_000_000, year: 2025, month: 3)
        context.insert(budget)

        let day = date(2025, 3, 12)
        let idrExpense = MoneyTransaction(
            amount: 500_000,
            type: .expense,
            date: day,
            account: idrAccount,
            category: food
        )
        let usdExpense = MoneyTransaction(
            amount: 600_000,
            type: .expense,
            date: day,
            account: usdAccount,
            category: food
        )
        context.insert(idrExpense)
        context.insert(usdExpense)
        let transactions = [idrExpense, usdExpense]

        let idrProgress = BudgetService.progress(
            for: budget,
            transactions: transactions,
            currencyCode: "IDR",
            calendar: calendar
        )
        XCTAssertEqual(idrProgress.spent, 500_000)
        XCTAssertEqual(idrProgress.percent, 50)
        XCTAssertEqual(idrProgress.status, .safe)

        let idrAlerts = BudgetService.collectAlerts(
            budgets: [budget],
            transactions: transactions,
            currencyCode: "IDR",
            calendar: calendar
        )
        XCTAssertTrue(idrAlerts.isEmpty)
        XCTAssertFalse(budget.notified80)
        XCTAssertFalse(budget.notified100)

        let allCurrenciesProgress = BudgetService.progress(
            for: budget,
            transactions: transactions,
            calendar: calendar
        )
        XCTAssertEqual(allCurrenciesProgress.spent, 1_100_000)
        XCTAssertEqual(allCurrenciesProgress.percent, 110)
        XCTAssertEqual(allCurrenciesProgress.status, .exceeded)

        let allCurrenciesAlerts = BudgetService.collectAlerts(
            budgets: [budget],
            transactions: transactions,
            calendar: calendar
        )
        XCTAssertEqual(allCurrenciesAlerts, [
            BudgetAlert(budgetID: budget.id, categoryName: "Food", level: .exceeded, percent: 110)
        ])
    }
}

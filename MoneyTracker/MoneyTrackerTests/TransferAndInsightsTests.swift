import XCTest
import SwiftData
@testable import MoneyTracker

@MainActor
final class TransferAndInsightsTests: XCTestCase {
    private var container: ModelContainer!

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    // MARK: - Helpers

    private func makeContext() throws -> ModelContext {
        container = try PersistenceController.makeContainer(inMemory: true)
        return container.mainContext
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = 0
        comps.second = 0
        return calendar.date(from: comps)!
    }

    private func dec(_ text: String) -> Decimal {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
    }

    private func assertTransferError(
        _ expected: TransferError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () throws -> Void
    ) {
        XCTAssertThrowsError(try operation(), file: file, line: line) { error in
            XCTAssertEqual(error as? TransferError, expected, file: file, line: line)
        }
    }

    // MARK: - TransferService

    func testCreateTransferAdjustsAccountBalancesWhilePreservingTotalBalance() throws {
        let context = try makeContext()
        let bank = Account(name: "Bank", type: .bank, openingBalance: dec("1000000"), currencyCode: "IDR")
        let wallet = Account(name: "Wallet", type: .eWallet, openingBalance: dec("250000"), currencyCode: "IDR")
        context.insert(bank)
        context.insert(wallet)
        try context.save()

        let initialTotal = BalanceService.totalBalance(of: [bank, wallet], currencyCode: "IDR")
        XCTAssertEqual(initialTotal, dec("1250000"))

        let pairID = try TransferService.createTransfer(
            from: bank,
            to: wallet,
            amount: dec("300000"),
            date: date(2025, 3, 10),
            note: "Top up e-wallet",
            in: context
        )

        XCTAssertEqual(BalanceService.balance(of: bank), dec("700000"))
        XCTAssertEqual(BalanceService.balance(of: wallet), dec("550000"))
        XCTAssertEqual(BalanceService.totalBalance(of: [bank, wallet], currencyCode: "IDR"), initialTotal)

        let allTransactions = try context.fetch(FetchDescriptor<MoneyTransaction>())
        XCTAssertEqual(allTransactions.count, 2)
        XCTAssertTrue(allTransactions.allSatisfy { $0.transferPairID == pairID && $0.isTransfer && $0.category == nil })
        XCTAssertEqual(allTransactions.first { $0.account?.id == bank.id }?.type, .expense)
        XCTAssertEqual(allTransactions.first { $0.account?.id == wallet.id }?.type, .income)
    }

    func testBalanceTotalsBreakdownAndBudgetSpentIgnoreTransfers() throws {
        let context = try makeContext()
        let bank = Account(name: "Checking", type: .bank, openingBalance: dec("2000"), currencyCode: "USD")
        let savings = Account(name: "Savings", type: .bank, openingBalance: dec("5000"), currencyCode: "USD")
        let food = Category(name: "Food", symbolName: "fork.knife", colorHex: "#FF9500", kind: .expense)
        let salary = Category(name: "Salary", symbolName: "banknote.fill", colorHex: "#34C759", kind: .income)
        context.insert(bank)
        context.insert(savings)
        context.insert(food)
        context.insert(salary)

        let day = date(2025, 3, 15)
        let range = DateRange.month(year: 2025, month: 3, calendar: calendar)

        // Real income and expense transactions
        context.insert(MoneyTransaction(amount: dec("3000"), type: .income, date: day, note: "Payday", account: bank, category: salary))
        context.insert(MoneyTransaction(amount: dec("125.50"), type: .expense, date: day, note: "Groceries", account: bank, category: food))
        try context.save()

        // Standard transfer via TransferService
        _ = try TransferService.createTransfer(
            from: bank,
            to: savings,
            amount: dec("1000"),
            date: day,
            note: "Move to savings",
            in: context
        )

        // Even a transfer leg carrying a category reference must be ignored by totals, breakdown, and budgets.
        let taggedTransfer = MoneyTransaction(
            amount: dec("400"),
            type: .expense,
            date: day,
            note: "Categorized transfer leg",
            account: bank,
            category: food,
            transferPairID: UUID()
        )
        context.insert(taggedTransfer)
        try context.save()

        let transactions = try context.fetch(FetchDescriptor<MoneyTransaction>())
        XCTAssertEqual(transactions.count, 5)

        let totals = BalanceService.totals(of: transactions, in: range, currencyCode: "USD")
        XCTAssertEqual(totals.income, dec("3000"))
        XCTAssertEqual(totals.expense, dec("125.50"))

        let breakdown = BalanceService.expenseBreakdown(of: transactions, in: range, currencyCode: "USD")
        XCTAssertEqual(breakdown.count, 1)
        XCTAssertEqual(breakdown.first?.category?.id, food.id)
        XCTAssertEqual(breakdown.first?.total, dec("125.50"))

        let foodSpent = BudgetService.spent(categoryID: food.id, in: range, transactions: transactions)
        XCTAssertEqual(foodSpent, dec("125.50"))
    }

    func testDeleteTransactionOrPairDeletesBothLegsAtomicallyFromEitherSide() throws {
        let context = try makeContext()
        let source = Account(name: "Cash", type: .cash, openingBalance: dec("500000"), currencyCode: "IDR")
        let destination = Account(name: "Bank", type: .bank, openingBalance: dec("1000000"), currencyCode: "IDR")
        let food = Category(name: "Food", symbolName: "fork.knife", colorHex: "#FF9500", kind: .expense)
        context.insert(source)
        context.insert(destination)
        context.insert(food)

        let regular = MoneyTransaction(
            amount: dec("50000"),
            type: .expense,
            date: date(2025, 3, 12),
            note: "Lunch",
            account: source,
            category: food
        )
        context.insert(regular)
        try context.save()

        // First pair: delete via the outgoing (.expense) leg
        let firstPairID = try TransferService.createTransfer(
            from: source,
            to: destination,
            amount: dec("100000"),
            date: date(2025, 3, 12),
            in: context
        )
        let outgoingLeg = try XCTUnwrap(
            try context.fetch(FetchDescriptor<MoneyTransaction>()).first {
                $0.transferPairID == firstPairID && $0.type == .expense
            }
        )
        try TransferService.deleteTransactionOrPair(outgoingLeg, in: context)

        let afterFirstDelete = try context.fetch(FetchDescriptor<MoneyTransaction>())
        XCTAssertEqual(afterFirstDelete.count, 1)
        XCTAssertEqual(afterFirstDelete.first?.id, regular.id)
        XCTAssertEqual(BalanceService.balance(of: source), dec("450000"))
        XCTAssertEqual(BalanceService.balance(of: destination), dec("1000000"))

        // Second pair: delete via the incoming (.income) leg
        let secondPairID = try TransferService.createTransfer(
            from: source,
            to: destination,
            amount: dec("200000"),
            date: date(2025, 3, 13),
            in: context
        )
        let incomingLeg = try XCTUnwrap(
            try context.fetch(FetchDescriptor<MoneyTransaction>()).first {
                $0.transferPairID == secondPairID && $0.type == .income
            }
        )
        try TransferService.deleteTransactionOrPair(incomingLeg, in: context)

        let afterSecondDelete = try context.fetch(FetchDescriptor<MoneyTransaction>())
        XCTAssertEqual(afterSecondDelete.count, 1)
        XCTAssertEqual(afterSecondDelete.first?.id, regular.id)
        XCTAssertEqual(BalanceService.balance(of: source), dec("450000"))
        XCTAssertEqual(BalanceService.balance(of: destination), dec("1000000"))
    }

    func testCreateTransferRejectsMissingSameAccountAndCurrencyMismatch() throws {
        let context = try makeContext()
        let idrCash = Account(name: "IDR Cash", type: .cash, openingBalance: dec("100000"), currencyCode: "IDR")
        let usdBank = Account(name: "USD Bank", type: .bank, openingBalance: dec("500"), currencyCode: "USD")
        context.insert(idrCash)
        context.insert(usdBank)
        try context.save()

        assertTransferError(.accountsRequired) {
            _ = try TransferService.createTransfer(from: nil, to: idrCash, amount: dec("10000"), in: context)
        }
        assertTransferError(.accountsRequired) {
            _ = try TransferService.createTransfer(from: idrCash, to: nil, amount: dec("10000"), in: context)
        }
        assertTransferError(.accountsRequired) {
            _ = try TransferService.createTransfer(from: nil, to: nil, amount: dec("10000"), in: context)
        }
        assertTransferError(.sameAccount) {
            _ = try TransferService.createTransfer(from: idrCash, to: idrCash, amount: dec("10000"), in: context)
        }
        assertTransferError(.currencyMismatch) {
            _ = try TransferService.createTransfer(from: idrCash, to: usdBank, amount: dec("10000"), in: context)
        }

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<MoneyTransaction>()), 0)
    }

    // MARK: - SavingsGoal

    func testSavingsGoalPercentCompleteFloorsAndCompletionState() {
        let almostDone = SavingsGoal(
            name: "Emergency Fund",
            targetAmount: dec("1000"),
            savedAmount: dec("999.9"),
            currencyCode: "USD"
        )
        XCTAssertEqual(almostDone.percentComplete, 99)
        XCTAssertFalse(almostDone.isCompleted)
        XCTAssertEqual(almostDone.remainingAmount, dec("0.1"))

        let exact = SavingsGoal(
            name: "Laptop",
            targetAmount: dec("1500"),
            savedAmount: dec("1500"),
            currencyCode: "USD"
        )
        XCTAssertEqual(exact.percentComplete, 100)
        XCTAssertTrue(exact.isCompleted)
        XCTAssertEqual(exact.remainingAmount, 0)
        XCTAssertEqual(exact.progressFraction, 1.0, accuracy: 0.0001)

        let exceeded = SavingsGoal(
            name: "Holiday",
            targetAmount: dec("1000"),
            savedAmount: dec("1250"),
            currencyCode: "USD"
        )
        XCTAssertEqual(exceeded.percentComplete, 125)
        XCTAssertTrue(exceeded.isCompleted)
        XCTAssertEqual(exceeded.remainingAmount, 0)
        XCTAssertEqual(exceeded.progressFraction, 1.0, accuracy: 0.0001)

        let zeroTarget = SavingsGoal(name: "Zero", targetAmount: 0, savedAmount: dec("100"), currencyCode: "USD")
        XCTAssertEqual(zeroTarget.percentComplete, 0)
        XCTAssertFalse(zeroTarget.isCompleted)
        XCTAssertEqual(zeroTarget.remainingAmount, 0)
    }

    func testSavingsGoalSuggestedMonthlyContribution() {
        let now = date(2025, 3, 1)

        // Exact 6-month horizon: 6_000_000 / 6 = 1_000_000
        let sixMonthGoal = SavingsGoal(
            name: "Emergency",
            targetAmount: dec("10000000"),
            savedAmount: dec("4000000"),
            currencyCode: "IDR",
            targetDate: date(2025, 9, 1)
        )
        XCTAssertEqual(
            sixMonthGoal.suggestedMonthlyContribution(now: now, calendar: calendar),
            dec("1000000")
        )

        // Partial extra days (3 months + 14 days -> 4 months): 4_000 / 4 = 1_000
        let partialMonthGoal = SavingsGoal(
            name: "Camera",
            targetAmount: dec("5000"),
            savedAmount: dec("1000"),
            currencyCode: "USD",
            targetDate: date(2025, 6, 15)
        )
        XCTAssertEqual(
            partialMonthGoal.suggestedMonthlyContribution(now: now, calendar: calendar),
            dec("1000")
        )

        // Past target date returns full remaining amount immediately
        let overdueGoal = SavingsGoal(
            name: "Tax Reserve",
            targetAmount: dec("2000"),
            savedAmount: dec("500"),
            currencyCode: "USD",
            targetDate: date(2025, 2, 1)
        )
        XCTAssertEqual(
            overdueGoal.suggestedMonthlyContribution(now: now, calendar: calendar),
            dec("1500")
        )

        // Nil target date or already completed goal returns nil
        let undatedGoal = SavingsGoal(name: "Open", targetAmount: dec("1000"), savedAmount: 0, targetDate: nil)
        XCTAssertNil(undatedGoal.suggestedMonthlyContribution(now: now, calendar: calendar))

        let completedGoal = SavingsGoal(
            name: "Done",
            targetAmount: dec("1000"),
            savedAmount: dec("1000"),
            targetDate: date(2025, 9, 1)
        )
        XCTAssertNil(completedGoal.suggestedMonthlyContribution(now: now, calendar: calendar))
    }

    // MARK: - InsightsService

    func testMonthlyRecurringCommitmentNormalizesFrequenciesAndFiltersRules() throws {
        let context = try makeContext()
        let usdAccount = Account(name: "USD Checking", type: .bank, currencyCode: "USD")
        let idrAccount = Account(name: "IDR Cash", type: .cash, currencyCode: "IDR")
        context.insert(usdAccount)
        context.insert(idrAccount)

        let start = date(2025, 1, 1)
        // Included: daily ($10 * 30 = $300) + weekly ($30 * 13 / 3 = $130) + monthly ($500) = $930
        let dailyExpense = RecurringRule(amount: dec("10"), type: .expense, frequency: .daily, startDate: start, account: usdAccount)
        let weeklyExpense = RecurringRule(amount: dec("30"), type: .expense, frequency: .weekly, startDate: start, account: usdAccount)
        let monthlyExpense = RecurringRule(amount: dec("500"), type: .expense, frequency: .monthly, startDate: start, account: usdAccount)

        // Excluded: paused rule, income rule, and different currency rule
        let pausedExpense = RecurringRule(amount: dec("999"), type: .expense, frequency: .monthly, startDate: start, account: usdAccount)
        pausedExpense.isActive = false
        let monthlyIncome = RecurringRule(amount: dec("4000"), type: .income, frequency: .monthly, startDate: start, account: usdAccount)
        let otherCurrencyExpense = RecurringRule(amount: dec("150000"), type: .expense, frequency: .monthly, startDate: start, account: idrAccount)

        let rules = [dailyExpense, weeklyExpense, monthlyExpense, pausedExpense, monthlyIncome, otherCurrencyExpense]
        rules.forEach { context.insert($0) }

        let commitment = InsightsService.monthlyRecurringCommitment(rules: rules, currencyCode: "USD")
        XCTAssertEqual(commitment, dec("930"))
    }

    func testEvaluateComputesRunwayHighestWeekdayAndLargestExpenseWhileIgnoringTransfers() throws {
        let context = try makeContext()
        let bank = Account(name: "Bank", type: .bank, openingBalance: dec("10000000"), currencyCode: "IDR")
        let wallet = Account(name: "Wallet", type: .eWallet, openingBalance: dec("2000000"), currencyCode: "IDR")
        let usdAccount = Account(name: "USD", type: .bank, openingBalance: dec("9999"), currencyCode: "USD")

        let food = Category(name: "Food", symbolName: "fork.knife", colorHex: "#FF9500", kind: .expense)
        let shopping = Category(name: "Shopping", symbolName: "bag.fill", colorHex: "#FF2D55", kind: .expense)
        let rent = Category(name: "Bills", symbolName: "doc.text.fill", colorHex: "#AF52DE", kind: .expense)

        [bank, wallet, usdAccount].forEach { context.insert($0) }
        [food, shopping, rent].forEach { context.insert($0) }

        // Trailing 3 months for `now` in March 2025 spans Jan 1 ..< Apr 1.
        // Jan: 1_000_000, Feb: 800_000, Mar: 300_000 + 500_000 + 400_000 = 1_200_000.
        // Total 3-month real expense = 3_000_000 -> average monthly expense = 1_000_000.
        // Remaining IDR total balance = (10_000_000 + 2_000_000) - 3_000_000 = 9_000_000 -> runway = 9.0 months.
        context.insert(MoneyTransaction(amount: dec("1000000"), type: .expense, date: date(2025, 1, 15), account: bank, category: rent))
        context.insert(MoneyTransaction(amount: dec("800000"), type: .expense, date: date(2025, 2, 15), account: bank, category: rent))

        // March 2025 transactions:
        // 2025-03-05 is Wednesday (weekday 4): 300_000
        // 2025-03-08 is Saturday  (weekday 7): 500_000 (Shopping - single largest real expense)
        // 2025-03-15 is Saturday  (weekday 7): 400_000 (Food) -> Saturday total = 900_000
        context.insert(MoneyTransaction(amount: dec("300000"), type: .expense, date: date(2025, 3, 5), account: bank, category: food))
        context.insert(MoneyTransaction(amount: dec("500000"), type: .expense, date: date(2025, 3, 8), account: bank, category: shopping))
        context.insert(MoneyTransaction(amount: dec("400000"), type: .expense, date: date(2025, 3, 15), account: wallet, category: food))

        // Foreign currency expense on Thursday must be ignored for IDR insights
        context.insert(MoneyTransaction(amount: dec("9000"), type: .expense, date: date(2025, 3, 6), account: usdAccount, category: shopping))
        try context.save()

        // Large internal transfer on Sunday 2025-03-09 (weekday 1) must be ignored everywhere
        _ = try TransferService.createTransfer(
            from: bank,
            to: wallet,
            amount: dec("5000000"),
            date: date(2025, 3, 9),
            note: "Sunday rebalance",
            in: context
        )

        let rule = RecurringRule(amount: dec("250000"), type: .expense, frequency: .monthly, startDate: date(2025, 1, 1), account: bank, category: rent)
        context.insert(rule)
        try context.save()

        let marchRange = DateRange.month(year: 2025, month: 3, calendar: calendar)
        let allTransactions = try context.fetch(FetchDescriptor<MoneyTransaction>())
        let insights = InsightsService.evaluate(
            accounts: [bank, wallet, usdAccount],
            transactions: allTransactions,
            recurringRules: [rule],
            in: marchRange,
            currencyCode: "IDR",
            now: date(2025, 3, 15),
            calendar: calendar
        )

        XCTAssertEqual(insights.monthlyRecurringCommitment, dec("250000"))
        XCTAssertEqual(insights.emergencyRunwayMonths, dec("9"))
        XCTAssertEqual(insights.highestSpendingWeekday, 7) // Saturday, not Sunday's 5M transfer
        XCTAssertEqual(insights.largestExpenseAmount, dec("500000"))
        XCTAssertEqual(insights.largestExpenseCategory, "Shopping")
    }

    // MARK: - CSV Formula-Guard Bijection

    func testCSVLeadingApostropheFormulaGuardIsLosslessBijection() throws {
        let cases = [
            "=1+1",
            "'=1+1",
            "''=1+1",
            "'plain",
            "''plain",
            "+SUM(A1)",
            "'+SUM(A1)",
            "'-42",
            "'@handle"
        ]

        // Direct escape -> unescapeFormulaGuard bijection
        for original in cases {
            let escaped = CSVService.escape(original)
            if original.drop(while: { $0 == "'" }).first.map({ "=+-@\t\r".contains($0) }) == true {
                XCTAssertEqual(escaped, "'" + original, "Expected extra guard apostrophe for \(original)")
            } else {
                XCTAssertEqual(escaped, original, "Plain leading apostrophe should stay untouched for \(original)")
            }
            let roundTripped = CSVService.unescapeFormulaGuard(escaped)
            XCTAssertEqual(roundTripped, original, "Bijection failed for \(original)")
        }

        // Full CSVService export -> parse round-trip
        let context = try makeContext()
        let account = Account(name: "Cash", currencyCode: "IDR")
        let category = Category(name: "Food", symbolName: "fork.knife", colorHex: "#FF9500", kind: .expense)
        context.insert(account)
        context.insert(category)

        let csvSamples = ["=1+1", "'=1+1", "''=1+1", "'plain"]
        for (index, sample) in csvSamples.enumerated() {
            context.insert(
                MoneyTransaction(
                    amount: Decimal(index + 1) * 1_000,
                    type: .expense,
                    date: date(2025, 3, index + 1),
                    note: sample,
                    account: account,
                    category: category
                )
            )
        }
        try context.save()

        let service = CSVService(timeZone: TimeZone(identifier: "UTC")!)
        let exported = service.export(try context.fetch(FetchDescriptor<MoneyTransaction>()))
        let parsed = try service.parse(exported)
        XCTAssertEqual(parsed.rows.map(\.note), csvSamples)
    }
}

import Foundation
import SwiftData

/// Deterministic sample data for SwiftUI previews.
///
/// - The in-memory `container` is built once, on first access, and is never persisted.
/// - All "random" values come from a fixed-seed generator, so every launch produces the same
///   amounts, categories and days. Only the *dates* are anchored to today so the data always
///   covers the last six months and the current-month budgets are meaningful.
///
/// Usage: `.modelContainer(SampleData.container)`
@MainActor
enum SampleData {

    // MARK: Container

    static let container: ModelContainer = makeSeededContainer()

    static var context: ModelContext { container.mainContext }

    /// A container with only the default categories and starter account (empty-state previews).
    static func makeEmptyContainer() -> ModelContainer {
        do {
            let container = try PersistenceController.makeContainer(inMemory: true)
            try DefaultData.seedIfNeeded(in: container.mainContext, currencyCode: currencyCode)
            return container
        } catch {
            fatalError("SampleData: could not create empty container: \(error)")
        }
    }

    // MARK: Helpers for previews

    static let currencyCode = "IDR"

    static var accounts: [Account] {
        let all = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        return all.sorted { $0.createdAt < $1.createdAt }
    }

    static var account: Account {
        accounts.first ?? Account(name: "Cash", currencyCode: currencyCode)
    }

    static var categories: [Category] {
        (try? context.fetch(FetchDescriptor<Category>())) ?? []
    }

    static var transactions: [MoneyTransaction] {
        let all = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        return all.sorted { $0.date > $1.date }
    }

    static var budgets: [Budget] {
        (try? context.fetch(FetchDescriptor<Budget>())) ?? []
    }

    static var recurringRules: [RecurringRule] {
        (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
    }

    static var savingsGoals: [SavingsGoal] {
        (try? context.fetch(FetchDescriptor<SavingsGoal>())) ?? []
    }

    /// Default category by localization key, e.g. `"category.food"`.
    static func category(key: String) -> Category? {
        categories.first { $0.localizationKey == key }
    }

    static var sampleTransaction: MoneyTransaction {
        transactions.first ?? MoneyTransaction(amount: 25_000, type: .expense)
    }

    static var sampleBudget: Budget {
        budgets.first ?? Budget(category: nil, limit: 1_000_000, year: 2000, month: 1)
    }

    static var sampleRule: RecurringRule {
        recurringRules.first ?? RecurringRule(amount: 100_000, type: .expense, frequency: .monthly, startDate: Date())
    }

    // MARK: Deterministic generator

    /// SplitMix64: tiny, fast and fully determined by its seed.
    private struct SeededGenerator: RandomNumberGenerator {
        private var state: UInt64

        init(seed: UInt64) { state = seed }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    // MARK: Seeding

    private static func makeSeededContainer() -> ModelContainer {
        do {
            let container = try PersistenceController.makeContainer(inMemory: true)
            try seed(container.mainContext)
            return container
        } catch {
            fatalError("SampleData: could not seed container: \(error)")
        }
    }

    private static func seed(_ context: ModelContext) throws {
        try DefaultData.seedIfNeeded(in: context, currencyCode: currencyCode)

        let calendar = Calendar.current
        var generator = SeededGenerator(seed: 0x4D6F_6E65_7954_7261) // "MoneyTra"

        // Accounts: the seeded cash account plus a bank and an e-wallet.
        let existingAccounts = try context.fetch(FetchDescriptor<Account>())
        guard let cash = existingAccounts.first else { return }
        cash.openingBalance = 500_000
        let bank = Account(name: "BCA", type: .bank, openingBalance: 5_000_000, currencyCode: currencyCode)
        let wallet = Account(name: "GoPay", type: .eWallet, openingBalance: 250_000, currencyCode: currencyCode)
        context.insert(bank)
        context.insert(wallet)
        let spendingAccounts = [cash, bank, wallet]

        // Categories by key, in the fixed order of DefaultData (fetch order is not guaranteed).
        let fetched = try context.fetch(FetchDescriptor<Category>())
        var byKey: [String: Category] = [:]
        for category in fetched {
            if let key = category.localizationKey { byKey[key] = category }
        }
        func category(_ key: String) -> Category? { byKey[key] }

        let food = category("category.food")
        let transport = category("category.transport")
        let otherExpenseKeys = [
            "category.bills", "category.shopping", "category.health",
            "category.entertainment", "category.education", "category.other.expense"
        ]
        let allExpenseKeys = ["category.food", "category.transport"] + otherExpenseKeys

        let notes: [String: [String]] = [
            "category.food": ["Lunch", "Groceries", "Coffee", "Dinner with friends"],
            "category.transport": ["Fuel", "Online taxi", "Train ticket"],
            "category.bills": ["Electricity", "Internet", "Water"],
            "category.shopping": ["New shoes", "Phone case", "Clothes"],
            "category.health": ["Pharmacy", "Doctor visit"],
            "category.entertainment": ["Cinema", "Games", "Concert"],
            "category.education": ["Online course", "Books"],
            "category.other.expense": ["Miscellaneous", "Gift"]
        ]

        guard let monthStart = calendar.dateInterval(of: .month, for: Date())?.start else { return }

        func moment(monthsAgo: Int, day: Int, hour: Int) -> Date {
            let base = calendar.date(byAdding: .month, value: -monthsAgo, to: monthStart) ?? monthStart
            let dayDate = calendar.date(byAdding: .day, value: day - 1, to: base) ?? base
            return calendar.date(byAdding: .hour, value: hour, to: dayDate) ?? dayDate
        }

        func addExpense(key: String, monthsAgo: Int, using generator: inout SeededGenerator) {
            let amount = Int.random(in: 8...250, using: &generator) * 1_000
            let day = Int.random(in: 1...28, using: &generator)
            let hour = Int.random(in: 7...21, using: &generator)
            let account = spendingAccounts[Int.random(in: 0..<spendingAccounts.count, using: &generator)]
            let options = notes[key] ?? [""]
            let note = options[Int.random(in: 0..<options.count, using: &generator)]
            context.insert(MoneyTransaction(
                amount: Decimal(amount), type: .expense,
                date: moment(monthsAgo: monthsAgo, day: day, hour: hour),
                note: note, account: account, category: category(key)
            ))
        }

        // 1. Salary on the 1st of every month, six months including the current one (6 tx).
        for monthsAgo in 0...5 {
            context.insert(MoneyTransaction(
                amount: 12_000_000, type: .income,
                date: moment(monthsAgo: monthsAgo, day: 1, hour: 9),
                note: "Monthly salary", account: bank, category: category("category.salary")
            ))
        }

        // 2. Five past months of varied expenses (9 per month = 45 tx).
        for monthsAgo in 1...5 {
            for _ in 0..<9 {
                let key = allExpenseKeys[Int.random(in: 0..<allExpenseKeys.count, using: &generator)]
                addExpense(key: key, monthsAgo: monthsAgo, using: &generator)
            }
        }

        // 3. Current month: random spending outside Food/Transport (6 tx) ...
        for _ in 0..<6 {
            let key = otherExpenseKeys[Int.random(in: 0..<otherExpenseKeys.count, using: &generator)]
            addExpense(key: key, monthsAgo: 0, using: &generator)
        }

        // ... plus exact Food and Transport totals so the budgets sit at 80 % and 108 %.
        let current = calendar.yearAndMonth(of: monthStart)
        let foodSpend: [(Int, String)] = [(300_000, "Groceries"), (250_000, "Restaurants"), (250_000, "Coffee & snacks")]
        for (index, entry) in foodSpend.enumerated() {
            context.insert(MoneyTransaction(
                amount: Decimal(entry.0), type: .expense,
                date: moment(monthsAgo: 0, day: 1, hour: 10 + index),
                note: entry.1, account: wallet, category: food
            ))
        }
        let transportSpend: [(Int, String)] = [(300_000, "Fuel"), (240_000, "Online taxi")]
        for (index, entry) in transportSpend.enumerated() {
            context.insert(MoneyTransaction(
                amount: Decimal(entry.0), type: .expense,
                date: moment(monthsAgo: 0, day: 1, hour: 14 + index),
                note: entry.1, account: cash, category: transport
            ))
        }

        // Budgets for the current month.
        context.insert(Budget(category: food, limit: 1_000_000, year: current.year, month: current.month))      // 800 000 → 80 %
        context.insert(Budget(category: transport, limit: 500_000, year: current.year, month: current.month))   // 540 000 → 108 %
        context.insert(Budget(category: category("category.shopping"), limit: 3_000_000, year: current.year, month: current.month))
        context.insert(Budget(category: category("category.entertainment"), limit: 1_000_000, year: current.year, month: current.month))

        // Recurring rules start next month so previews never auto-generate extra transactions.
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
        context.insert(RecurringRule(
            amount: 1_500_000, type: .expense, frequency: .monthly, startDate: nextMonth,
            note: "Rent", account: bank, category: category("category.bills")
        ))
        context.insert(RecurringRule(
            amount: 54_000, type: .expense, frequency: .monthly,
            startDate: calendar.date(byAdding: .day, value: 4, to: nextMonth) ?? nextMonth,
            note: "Streaming subscription", account: wallet, category: category("category.entertainment")
        ))

        // Sample savings goals.
        let sixMonthsAhead = calendar.date(byAdding: .month, value: 6, to: monthStart)
        let oneYearAhead = calendar.date(byAdding: .year, value: 1, to: monthStart)
        context.insert(SavingsGoal(
            name: "Emergency Fund",
            targetAmount: 30_000_000,
            savedAmount: 18_500_000,
            currencyCode: currencyCode,
            targetDate: oneYearAhead,
            symbolName: "shield.lefthalf.filled",
            colorHex: "#34C759",
            note: "6 months of essential expenses"
        ))
        context.insert(SavingsGoal(
            name: "Bali Trip",
            targetAmount: 8_000_000,
            savedAmount: 5_200_000,
            currencyCode: currencyCode,
            targetDate: sixMonthsAhead,
            symbolName: "airplane",
            colorHex: "#007AFF",
            note: "Flights and hotel"
        ))

        try context.save()
    }
}

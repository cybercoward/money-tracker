import XCTest
import SwiftData
@testable import MoneyTracker

@MainActor
final class CSVServiceTests: XCTestCase {
    private var container: ModelContainer!
    private let utc = TimeZone(identifier: "UTC")!
    private let headerLine = "date,type,amount,currency,category,account,note"

    private var service: CSVService { CSVService(timeZone: utc) }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }

    // MARK: Helpers

    private func makeContext() throws -> ModelContext {
        container = try PersistenceController.makeContainer(inMemory: true)
        return container.mainContext
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        return calendar.date(from: comps)!
    }

    private func dec(_ text: String) -> Decimal {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
    }

    private func csv(_ lines: [String]) -> String {
        lines.joined(separator: "\r\n") + "\r\n"
    }

    private func expectError(
        _ expected: CSVError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: () throws -> Void
    ) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? CSVError, expected, file: file, line: line)
        }
    }

    private func count<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<T>())
    }

    // MARK: Export escaping

    func testEscapeLeavesPlainTextAlone() {
        XCTAssertEqual(CSVService.escape("hello world"), "hello world")
        XCTAssertEqual(CSVService.escape(""), "")
    }

    func testEscapeQuotesCommasQuotesAndNewlines() {
        XCTAssertEqual(CSVService.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(CSVService.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSVService.escape("line1\nline2"), "\"line1\nline2\"")
        XCTAssertEqual(CSVService.escape("a\r\nb"), "\"a\r\nb\"")
    }

    func testFormulaInjectionGuard() {
        XCTAssertEqual(CSVService.escape("=1+1"), "'=1+1")
        XCTAssertEqual(CSVService.escape("+1"), "'+1")
        XCTAssertEqual(CSVService.escape("-1"), "'-1")
        XCTAssertEqual(CSVService.escape("@SUM(A1)"), "'@SUM(A1)")
        XCTAssertEqual(CSVService.escape("\tcmd"), "'\tcmd")
        // Formula guard and quoting combine.
        XCTAssertEqual(CSVService.escape("=HYPERLINK(\"x\",\"y\")"), "\"'=HYPERLINK(\"\"x\"\",\"\"y\"\")\"")
        // Only the first character matters.
        XCTAssertEqual(CSVService.escape("a=b"), "a=b")
    }

    func testUnescapeFormulaGuard() {
        XCTAssertEqual(CSVService.unescapeFormulaGuard("'=1+1"), "=1+1")
        XCTAssertEqual(CSVService.unescapeFormulaGuard("'-5"), "-5")
        XCTAssertEqual(CSVService.unescapeFormulaGuard("'abc"), "'abc")
        XCTAssertEqual(CSVService.unescapeFormulaGuard("'"), "'")
        XCTAssertEqual(CSVService.unescapeFormulaGuard("plain"), "plain")
    }

    func testExportProducesHeaderAndCRLFRows() throws {
        let context = try makeContext()
        let account = Account(name: "Cash", currencyCode: "IDR")
        let category = Category(name: "Food", symbolName: "tag.fill", colorHex: "#8E8E93", kind: .expense)
        context.insert(account)
        context.insert(category)
        context.insert(MoneyTransaction(amount: dec("15000"), type: .expense, date: date(2025, 3, 15),
                                        note: "lunch", account: account, category: category))

        let output = service.export(try context.fetch(FetchDescriptor<MoneyTransaction>()))
        XCTAssertEqual(output, headerLine + "\r\n" + "2025-03-15,expense,15000,IDR,Food,Cash,lunch\r\n")
    }

    func testExportEscapesSpecialCharactersInFields() throws {
        let context = try makeContext()
        let account = Account(name: "Bank, Main", currencyCode: "USD")
        let category = Category(name: "Food \"Out\"", symbolName: "tag.fill", colorHex: "#8E8E93", kind: .expense)
        context.insert(account)
        context.insert(category)
        context.insert(MoneyTransaction(amount: dec("12.5"), type: .expense, date: date(2025, 3, 15),
                                        note: "a,b\nc", account: account, category: category))

        let output = service.export(try context.fetch(FetchDescriptor<MoneyTransaction>()))
        XCTAssertTrue(output.contains("\"Bank, Main\""))
        XCTAssertTrue(output.contains("\"Food \"\"Out\"\"\""))
        XCTAssertTrue(output.contains("\"a,b\nc\""))
        XCTAssertTrue(output.contains(",12.5,USD,"))
    }

    func testExportSortsByDate() throws {
        let context = try makeContext()
        let account = Account(name: "Cash", currencyCode: "IDR")
        context.insert(account)
        context.insert(MoneyTransaction(amount: 2, type: .expense, date: date(2025, 3, 20), note: "later", account: account))
        context.insert(MoneyTransaction(amount: 1, type: .expense, date: date(2025, 3, 10), note: "earlier", account: account))

        let lines = service.export(try context.fetch(FetchDescriptor<MoneyTransaction>()))
            .components(separatedBy: "\r\n")
        XCTAssertTrue(lines[1].contains("earlier"))
        XCTAssertTrue(lines[2].contains("later"))
    }

    // MARK: Round trip

    func testExportImportRoundTripIsExact() throws {
        let source = try makeContext()
        let cash = Account(name: "Cash", currencyCode: "IDR")
        let bank = Account(name: "+Savings, Main", type: .bank, currencyCode: "USD")
        let food = Category(name: "Food", symbolName: "tag.fill", colorHex: "#8E8E93", kind: .expense)
        let salary = Category(name: "@Salary", symbolName: "tag.fill", colorHex: "#8E8E93", kind: .income)
        [cash, bank].forEach { source.insert($0) }
        [food, salary].forEach { source.insert($0) }

        source.insert(MoneyTransaction(amount: dec("15000"), type: .expense, date: date(2025, 1, 5),
                                       note: "=SUM(A1:A2)", account: cash, category: food))
        source.insert(MoneyTransaction(amount: dec("12.75"), type: .expense, date: date(2025, 1, 6),
                                       note: "-5 refund, \"partial\"", account: bank, category: food))
        source.insert(MoneyTransaction(amount: dec("3000000"), type: .income, date: date(2025, 1, 7),
                                       note: "line1\nline2", account: cash, category: salary))
        source.insert(MoneyTransaction(amount: dec("1"), type: .expense, date: date(2025, 1, 8),
                                       note: "", account: cash, category: food))
        try source.save()

        let exported = service.export(try source.fetch(FetchDescriptor<MoneyTransaction>()))
        let plan = try service.parse(exported)

        XCTAssertEqual(plan.rows, [
            ImportRow(date: date(2025, 1, 5), type: .expense, amount: dec("15000"), currency: "IDR",
                      categoryName: "Food", accountName: "Cash", note: "=SUM(A1:A2)"),
            ImportRow(date: date(2025, 1, 6), type: .expense, amount: dec("12.75"), currency: "USD",
                      categoryName: "Food", accountName: "+Savings, Main", note: "-5 refund, \"partial\""),
            ImportRow(date: date(2025, 1, 7), type: .income, amount: dec("3000000"), currency: "IDR",
                      categoryName: "@Salary", accountName: "Cash", note: "line1\nline2"),
            ImportRow(date: date(2025, 1, 8), type: .expense, amount: dec("1"), currency: "IDR",
                      categoryName: "Food", accountName: "Cash", note: "")
        ])

        // Import into a brand-new store and export again: byte-for-byte identical.
        let target = try makeContext()
        let summary = try service.commit(plan, into: target)
        XCTAssertEqual(summary, ImportSummary(imported: 4, skippedDuplicates: 0))
        let reExported = service.export(try target.fetch(FetchDescriptor<MoneyTransaction>()))
        XCTAssertEqual(reExported, exported)
    }

    // MARK: Tokenizer

    func testTokenizerBasicRows() throws {
        let parsed = try CSVService.tokenize("a,b,c\r\n1,2,3\r\n")
        XCTAssertEqual(parsed.rows, [["a", "b", "c"], ["1", "2", "3"]])
        XCTAssertEqual(parsed.lineNumbers, [1, 2])
    }

    func testTokenizerHandlesLFCRLFAndBareCR() throws {
        XCTAssertEqual(try CSVService.tokenize("a,b\nc,d").rows, [["a", "b"], ["c", "d"]])
        XCTAssertEqual(try CSVService.tokenize("a,b\r\nc,d\r\n").rows, [["a", "b"], ["c", "d"]])
        XCTAssertEqual(try CSVService.tokenize("a,b\rc,d").rows, [["a", "b"], ["c", "d"]])
    }

    func testTokenizerTrailingNewlineDoesNotAddRow() throws {
        XCTAssertEqual(try CSVService.tokenize("a\n").rows.count, 1)
        XCTAssertEqual(try CSVService.tokenize("a").rows.count, 1)
    }

    func testTokenizerQuotedFields() throws {
        let parsed = try CSVService.tokenize("\"a,b\",\"say \"\"hi\"\"\",plain\r\n")
        XCTAssertEqual(parsed.rows, [["a,b", "say \"hi\"", "plain"]])
    }

    func testTokenizerQuotedNewlinesStayInsideField() throws {
        let parsed = try CSVService.tokenize("a,\"line1\r\nline2\",c\r\nx,y,z\r\n")
        XCTAssertEqual(parsed.rows, [["a", "line1\r\nline2", "c"], ["x", "y", "z"]])
        XCTAssertEqual(parsed.lineNumbers, [1, 3])
    }

    func testTokenizerEmptyTrailingFieldIsKept() throws {
        XCTAssertEqual(try CSVService.tokenize("a,b,\r\n").rows, [["a", "b", ""]])
        XCTAssertEqual(try CSVService.tokenize(",\r\n").rows, [["", ""]])
    }

    func testTokenizerQuoteInsideUnquotedFieldIsLiteral() throws {
        XCTAssertEqual(try CSVService.tokenize("ab\"c,d").rows, [["ab\"c", "d"]])
    }

    func testTokenizerUnterminatedQuoteThrows() {
        expectError(.malformedQuotes) { _ = try CSVService.tokenize("a,\"never closed\r\nb,c") }
        expectError(.malformedQuotes) { _ = try CSVService.tokenize("\"") }
    }

    func testBOMIsStrippedWhenParsingData() throws {
        let text = csv([headerLine, "2025-03-01,expense,10,IDR,Food,Cash,x"])
        let data = Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
        let plan = try service.parse(data)
        XCTAssertEqual(plan.rows.count, 1)
    }

    func testCRLFAndLFFilesParseIdentically() throws {
        let rows = [headerLine, "2025-03-01,expense,10,IDR,Food,Cash,x", "2025-03-02,income,20,IDR,Pay,Cash,y"]
        let crlf = try service.parse(rows.joined(separator: "\r\n") + "\r\n")
        let lf = try service.parse(rows.joined(separator: "\n") + "\n")
        XCTAssertEqual(crlf, lf)
        XCTAssertEqual(crlf.rows.count, 2)
    }

    // MARK: Validation

    func testInvalidHeaderIsRejected() {
        expectError(.invalidHeader) { _ = try service.parse("date,type,amount\r\n2025-03-01,expense,10\r\n") }
        expectError(.invalidHeader) { _ = try service.parse("foo,bar\r\n") }
        expectError(.invalidHeader) { _ = try service.parse(Data([0xFF, 0xFE, 0xFD])) }
    }

    func testHeaderIsCaseAndWhitespaceInsensitive() throws {
        let text = csv([" Date , TYPE,Amount,currency,Category,account,NOTE", "2025-03-01,expense,10,IDR,Food,Cash,x"])
        XCTAssertEqual(try service.parse(text).rows.count, 1)
    }

    func testEmptyInputsAreRejected() {
        expectError(.empty) { _ = try service.parse("") }
        expectError(.empty) { _ = try service.parse(csv([headerLine])) }
        expectError(.empty) { _ = try service.parse(csv([headerLine, "", "  "])) }
    }

    func testRowErrorsCarryLineNumbersAndReasons() {
        let text = csv([
            headerLine,                                          // 1
            "2025-03-01,expense,10,IDR,Food,Cash,ok",             // 2 valid
            "2025-13-40,expense,10,IDR,Food,Cash,x",              // 3 bad date
            "2025-03-01,transfer,10,IDR,Food,Cash,x",             // 4 bad type
            "2025-03-01,expense,abc,IDR,Food,Cash,x",             // 5 bad amount
            "2025-03-01,expense,10,NOPE,Food,Cash,x",             // 6 bad currency
            "2025-03-01,expense,10,IDR,Food,,x",                  // 7 bad account
            "2025-03-01,expense,10,IDR,Food",                     // 8 column count
            "2025-03-01,expense,10,IDR,\(String(repeating: "c", count: 51)),Cash,x", // 9 bad category
            "2025-03-01,expense,10,IDR,Food,Cash,\(String(repeating: "n", count: 201))" // 10 bad note
        ])
        expectError(.invalidRows([
            CSVRowError(line: 3, reason: .badDate),
            CSVRowError(line: 4, reason: .badType),
            CSVRowError(line: 5, reason: .badAmount),
            CSVRowError(line: 6, reason: .badCurrency),
            CSVRowError(line: 7, reason: .badAccount),
            CSVRowError(line: 8, reason: .columnCount),
            CSVRowError(line: 9, reason: .badCategory),
            CSVRowError(line: 10, reason: .badNote)
        ])) { _ = try service.parse(text) }
    }

    func testAmountRulesAreEnforcedPerCurrency() {
        let text = csv([
            headerLine,
            "2025-03-01,expense,0,IDR,Food,Cash,zero",          // 2
            "2025-03-01,expense,-5,IDR,Food,Cash,negative",     // 3
            "2025-03-01,expense,10.5,IDR,Food,Cash,decimals",   // 4 IDR has 0 decimals
            "2025-03-01,expense,10.555,USD,Food,Cash,decimals", // 5
            "2025-03-01,expense,10.55,USD,Food,Cash,fine"       // 6 valid
        ])
        expectError(.invalidRows([
            CSVRowError(line: 2, reason: .badAmount),
            CSVRowError(line: 3, reason: .badAmount),
            CSVRowError(line: 4, reason: .badAmount),
            CSVRowError(line: 5, reason: .badAmount)
        ])) { _ = try service.parse(text) }
    }

    func testLineNumbersAccountForQuotedNewlinesAndBlankLines() {
        let text = csv([
            headerLine,                                             // 1
            "2025-03-01,expense,10,IDR,Food,Cash,\"a\nb\"",          // 2-3
            "",                                                     // 4 blank (skipped)
            "bad-date,expense,10,IDR,Food,Cash,x"                   // 5
        ])
        expectError(.invalidRows([CSVRowError(line: 5, reason: .badDate)])) { _ = try service.parse(text) }
    }

    func testBlankLinesBetweenRowsAreSkipped() throws {
        let text = csv([headerLine, "2025-03-01,expense,10,IDR,Food,Cash,x", "", "2025-03-02,expense,20,IDR,Food,Cash,y"])
        XCTAssertEqual(try service.parse(text).rows.count, 2)
    }

    func testErrorDescriptionNeverEchoesFileContent() {
        let error = CSVError.invalidRows([CSVRowError(line: 7, reason: .badAmount)])
        let description = error.errorDescription ?? ""
        XCTAssertTrue(description.contains("7"))
    }

    func testImportedFieldsAreSanitizedAndFormulaGuardRemoved() throws {
        let text = csv([headerLine, "2025-03-01,Expense,10,idr,  Food ,  Cash ,'=evil"])
        let row = try XCTUnwrap(try service.parse(text).rows.first)
        XCTAssertEqual(row.type, .expense)
        XCTAssertEqual(row.currency, "IDR")
        XCTAssertEqual(row.categoryName, "Food")
        XCTAssertEqual(row.accountName, "Cash")
        XCTAssertEqual(row.note, "=evil")
    }

    // MARK: Caps

    func testFileSizeCap() {
        let tooBig = Data(repeating: 0x20, count: CSVService.maxBytes + 1)
        expectError(.fileTooLarge) { _ = try service.parse(tooBig) }
    }

    func testRowCountCap() throws {
        // Header + maxRows data rows is allowed by the tokenizer ...
        let atLimit = String(repeating: "x\n", count: CSVService.maxRows + 1)
        XCTAssertEqual(try CSVService.tokenize(atLimit).rows.count, CSVService.maxRows + 1)

        // ... one more is not.
        let overLimit = String(repeating: "x\n", count: CSVService.maxRows + 2)
        expectError(.tooManyRows) { _ = try CSVService.tokenize(overLimit) }
        expectError(.tooManyRows) { _ = try service.parse(overLimit) }
    }

    func testTooManyNewEntitiesRollsBackEverything() throws {
        let context = try makeContext()
        let existing = Account(name: "Existing", currencyCode: "IDR")
        context.insert(existing)
        try context.save()

        let rows = (0...CSVService.maxNewEntities).map { index in
            ImportRow(date: date(2025, 3, 1), type: .expense, amount: 10, currency: "IDR",
                      categoryName: "Category \(index)", accountName: "Existing", note: "")
        }
        expectError(.tooManyNewEntities) { _ = try service.commit(ImportPlan(rows: rows), into: context) }

        XCTAssertEqual(try count(Category.self, in: context), 0)
        XCTAssertEqual(try count(MoneyTransaction.self, in: context), 0)
        XCTAssertEqual(try count(Account.self, in: context), 1)
    }

    // MARK: Commit

    func testCommitCreatesAccountsAndCategories() throws {
        let context = try makeContext()
        let plan = try service.parse(csv([
            headerLine,
            "2025-03-01,expense,10,IDR,Food,Wallet,a",
            "2025-03-02,income,20.50,USD,Gift,Dollar Bank,b",
            "2025-03-03,expense,30,IDR,Food,Wallet,c"
        ]))

        let summary = try service.commit(plan, into: context)
        XCTAssertEqual(summary, ImportSummary(imported: 3, skippedDuplicates: 0))

        let accounts = try context.fetch(FetchDescriptor<Account>())
        XCTAssertEqual(Set(accounts.map(\.name)), ["Wallet", "Dollar Bank"])
        XCTAssertEqual(accounts.first { $0.name == "Dollar Bank" }?.currencyCode, "USD")
        XCTAssertEqual(accounts.first { $0.name == "Wallet" }?.currencyCode, "IDR")
        XCTAssertTrue(accounts.allSatisfy { $0.type == .bank })

        let categories = try context.fetch(FetchDescriptor<Category>())
        XCTAssertEqual(categories.count, 2)
        XCTAssertEqual(categories.first { $0.name == "Food" }?.kind, .expense)
        XCTAssertEqual(categories.first { $0.name == "Gift" }?.kind, .income)

        XCTAssertEqual(try count(MoneyTransaction.self, in: context), 3)
    }

    func testCommitReusesExistingEntitiesCaseInsensitively() throws {
        let context = try makeContext()
        let account = Account(name: "Wallet", currencyCode: "IDR")
        let category = Category(name: "Food", symbolName: "tag.fill", colorHex: "#8E8E93", kind: .expense)
        context.insert(account)
        context.insert(category)
        try context.save()

        let plan = try service.parse(csv([headerLine, "2025-03-01,expense,10,IDR,food,WALLET,a"]))
        _ = try service.commit(plan, into: context)

        XCTAssertEqual(try count(Account.self, in: context), 1)
        XCTAssertEqual(try count(Category.self, in: context), 1)
        let tx = try XCTUnwrap(try context.fetch(FetchDescriptor<MoneyTransaction>()).first)
        XCTAssertEqual(tx.account?.id, account.id)
        XCTAssertEqual(tx.category?.id, category.id)
    }

    func testEmptyCategoryUsesFallbackWhenSeeded() throws {
        let context = try makeContext()
        try DefaultData.seedIfNeeded(in: context, currencyCode: "IDR")
        let plan = try service.parse(csv([
            headerLine,
            "2025-03-01,expense,10,IDR,,Cash,a",
            "2025-03-01,income,10,IDR,,Cash,b"
        ]))
        _ = try service.commit(plan, into: context)

        let transactions = try context.fetch(FetchDescriptor<MoneyTransaction>())
        XCTAssertEqual(transactions.first { $0.type == .expense }?.category?.localizationKey, "category.other.expense")
        XCTAssertEqual(transactions.first { $0.type == .income }?.category?.localizationKey, "category.other.income")
    }

    func testDuplicatesAreSkippedAndReimportIsIdempotent() throws {
        let context = try makeContext()
        let plan = try service.parse(csv([
            headerLine,
            "2025-03-01,expense,10,IDR,Food,Cash,coffee",
            "2025-03-02,expense,20,IDR,Food,Cash,tea"
        ]))

        XCTAssertEqual(try service.commit(plan, into: context), ImportSummary(imported: 2, skippedDuplicates: 0))
        XCTAssertEqual(try service.commit(plan, into: context), ImportSummary(imported: 0, skippedDuplicates: 2))
        XCTAssertEqual(try service.commit(plan, into: context), ImportSummary(imported: 0, skippedDuplicates: 2))

        XCTAssertEqual(try count(MoneyTransaction.self, in: context), 2)
        XCTAssertEqual(try count(Account.self, in: context), 1)
        XCTAssertEqual(try count(Category.self, in: context), 1)
    }

    func testGenuineDuplicatesInsideOneFileSurviveButReimportSkipsThem() throws {
        let context = try makeContext()
        let plan = try service.parse(csv([
            headerLine,
            "2025-03-01,expense,10,IDR,Food,Cash,coffee",
            "2025-03-01,expense,10,IDR,Food,Cash,coffee"
        ]))

        XCTAssertEqual(try service.commit(plan, into: context), ImportSummary(imported: 2, skippedDuplicates: 0))
        XCTAssertEqual(try service.commit(plan, into: context), ImportSummary(imported: 0, skippedDuplicates: 2))
        XCTAssertEqual(try count(MoneyTransaction.self, in: context), 2)
    }

    func testPartialOverlapOnlyImportsNewRows() throws {
        let context = try makeContext()
        let first = try service.parse(csv([headerLine, "2025-03-01,expense,10,IDR,Food,Cash,a"]))
        _ = try service.commit(first, into: context)

        let second = try service.parse(csv([
            headerLine,
            "2025-03-01,expense,10,IDR,Food,Cash,a",
            "2025-03-05,expense,99,IDR,Food,Cash,new"
        ]))
        XCTAssertEqual(try service.commit(second, into: context), ImportSummary(imported: 1, skippedDuplicates: 1))
        XCTAssertEqual(try count(MoneyTransaction.self, in: context), 2)
    }

    func testImportedDatesUseConfiguredTimeZone() throws {
        let context = try makeContext()
        let plan = try service.parse(csv([headerLine, "2025-03-15,expense,10,IDR,Food,Cash,a"]))
        _ = try service.commit(plan, into: context)
        let tx = try XCTUnwrap(try context.fetch(FetchDescriptor<MoneyTransaction>()).first)
        XCTAssertEqual(tx.date, date(2025, 3, 15))
    }

    func testTransferExportAndReimportPreservesTransferPairAndSkipsDuplicates() throws {
        let context = try makeContext()
        let bca = Account(name: "BCA", type: .bank, currencyCode: "IDR")
        let gopay = Account(name: "GoPay", type: .eWallet, currencyCode: "IDR")
        context.insert(bca)
        context.insert(gopay)
        try context.save()

        try TransferService.createTransfer(
            from: bca,
            to: gopay,
            amount: 250_000,
            date: date(2025, 4, 10),
            note: "Top up",
            in: context
        )

        let exported = service.export(try context.fetch(FetchDescriptor<MoneyTransaction>()))
        let tokenized = try CSVService.tokenize(exported)
        XCTAssertEqual(tokenized.rows.count, 3)
        XCTAssertEqual(tokenized.rows[1][4], "[Transfer]")
        XCTAssertEqual(tokenized.rows[2][4], "[Transfer]")

        let plan = try service.parse(exported)
        let sameContextSummary = try service.commit(plan, into: context)
        XCTAssertEqual(sameContextSummary.imported, 0)
        XCTAssertEqual(sameContextSummary.skippedDuplicates, 2)

        let freshContainer = try PersistenceController.makeContainer(inMemory: true)
        let freshContext = freshContainer.mainContext
        try DefaultData.seedIfNeeded(in: freshContext, currencyCode: "IDR")

        let freshSummary = try service.commit(plan, into: freshContext)
        XCTAssertEqual(freshSummary.imported, 2)
        XCTAssertEqual(freshSummary.skippedDuplicates, 0)

        let importedTransactions = try freshContext.fetch(FetchDescriptor<MoneyTransaction>())
        XCTAssertEqual(importedTransactions.count, 2)
        XCTAssertTrue(importedTransactions.allSatisfy { $0.isTransfer && $0.category == nil })

        let sharedPairID = try XCTUnwrap(importedTransactions.first?.transferPairID)
        XCTAssertTrue(importedTransactions.allSatisfy { $0.transferPairID == sharedPairID })

        let allCategories = try freshContext.fetch(FetchDescriptor<Category>())
        XCTAssertFalse(allCategories.contains {
            $0.name.caseInsensitiveCompare("[Transfer]") == .orderedSame ||
            $0.displayName.caseInsensitiveCompare("[Transfer]") == .orderedSame
        })

        let aprilRange = DateRange.month(year: 2025, month: 4, calendar: calendar)
        let totals = BalanceService.totals(of: importedTransactions, in: aprilRange, currencyCode: "IDR")
        XCTAssertEqual(totals.income, 0)
        XCTAssertEqual(totals.expense, 0)
    }
}

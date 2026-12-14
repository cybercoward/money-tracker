import XCTest
@testable import MoneyTracker

@MainActor
final class CurrencyFormatterTests: XCTestCase {
    private let enUS = Locale(identifier: "en_US")
    private let idID = Locale(identifier: "id_ID")

    private func dec(_ text: String) -> Decimal {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
    }

    /// Digits and separators only, with every kind of space removed (NBSP vs. regular space).
    private func compact(_ text: String) -> String {
        text.filter { !$0.isWhitespace && $0 != "\u{00A0}" && $0 != "\u{202F}" }
    }

    private func assertThrows(
        _ expression: @autoclosure () throws -> Decimal,
        _ expected: ValidationError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try expression(), file: file, line: line) { error in
            XCTAssertEqual(error as? ValidationError, expected, file: file, line: line)
        }
    }

    // MARK: Fraction digits

    func testFractionDigitsTable() {
        XCTAssertEqual(CurrencyFormatter.fractionDigits(for: "IDR"), 0)
        XCTAssertEqual(CurrencyFormatter.fractionDigits(for: "idr"), 0)
        XCTAssertEqual(CurrencyFormatter.fractionDigits(for: "JPY"), 0)
        XCTAssertEqual(CurrencyFormatter.fractionDigits(for: "USD"), 2)
        XCTAssertEqual(CurrencyFormatter.fractionDigits(for: "EUR"), 2)
        XCTAssertEqual(CurrencyFormatter(currencyCode: "usd", locale: enUS).currencyCode, "USD")
    }

    // MARK: Formatting

    func testIDRFormattingEnUS() {
        let formatter = CurrencyFormatter(currencyCode: "IDR", locale: enUS)
        let text = formatter.string(from: dec("1500000"))
        XCTAssertTrue(text.contains("1,500,000"), text)
        XCTAssertFalse(text.contains("."), "IDR must not show decimals: \(text)")
    }

    func testIDRFormattingIdID() {
        let formatter = CurrencyFormatter(currencyCode: "IDR", locale: idID)
        let text = formatter.string(from: dec("1500000"))
        XCTAssertTrue(text.contains("1.500.000"), text)
        XCTAssertFalse(text.contains(","), "IDR must not show decimals: \(text)")
    }

    func testIDRRoundsFractionalInputToWholeUnits() {
        let formatter = CurrencyFormatter(currencyCode: "IDR", locale: enUS)
        XCTAssertTrue(formatter.string(from: dec("1000.4")).contains("1,000"))
        XCTAssertFalse(formatter.string(from: dec("1000.4")).contains("."))
    }

    func testUSDFormattingEnUS() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertTrue(formatter.string(from: dec("1234.5")).contains("1,234.50"))
        XCTAssertTrue(formatter.string(from: dec("1234.5")).contains("$"))
        XCTAssertTrue(formatter.string(from: dec("0")).contains("0.00"))
    }

    func testUSDFormattingIdID() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: idID)
        XCTAssertTrue(formatter.string(from: dec("1234.5")).contains("1.234,50"))
    }

    func testUSDRoundsToCents() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertTrue(formatter.string(from: dec("2.345")).contains("2.35"))
        XCTAssertTrue(formatter.string(from: dec("2.344")).contains("2.34"))
    }

    func testPlainStringHasNoCurrencySymbol() {
        let usd = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertEqual(compact(usd.plainString(from: dec("1234.5"))), "1,234.50")
        let idr = CurrencyFormatter(currencyCode: "IDR", locale: idID)
        XCTAssertEqual(compact(idr.plainString(from: dec("1500000"))), "1.500.000")
    }

    func testSignedString() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertTrue(formatter.signedString(from: dec("5")).hasPrefix("+"))
        XCTAssertTrue(formatter.signedString(from: dec("-5")).hasPrefix("\u{2212}"))
        let zero = formatter.signedString(from: 0)
        XCTAssertFalse(zero.hasPrefix("+"))
        XCTAssertFalse(zero.hasPrefix("\u{2212}"))
    }

    // MARK: Parsing

    func testParseEnUS() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertEqual(formatter.parse("1234"), dec("1234"))
        XCTAssertEqual(formatter.parse("1234.5"), dec("1234.5"))
        XCTAssertEqual(formatter.parse("1,234.50"), dec("1234.50"))
        XCTAssertEqual(formatter.parse("  42.10 \n"), dec("42.10"))
        XCTAssertEqual(formatter.parse("0.07"), dec("0.07"))
    }

    func testParseIdID() {
        let formatter = CurrencyFormatter(currencyCode: "IDR", locale: idID)
        XCTAssertEqual(formatter.parse("1500000"), dec("1500000"))
        XCTAssertEqual(formatter.parse("1.500.000"), dec("1500000"))
        XCTAssertEqual(formatter.parse("12,5"), dec("12.5"))
        XCTAssertEqual(formatter.parse("1.234,50"), dec("1234.50"))
    }

    func testParseRejectsLetters() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertNil(formatter.parse("abc"))
        XCTAssertNil(formatter.parse("12a"))
        XCTAssertNil(formatter.parse("a12"))
        XCTAssertNil(formatter.parse("1e3"))
        XCTAssertNil(formatter.parse("$12"))
        XCTAssertNil(formatter.parse("Rp 100"))
    }

    func testParseRejectsEmptyAndWhitespace() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertNil(formatter.parse(""))
        XCTAssertNil(formatter.parse("   "))
        XCTAssertNil(formatter.parse("\n"))
    }

    func testParseRejectsDoubleDecimalSeparators() {
        let en = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertNil(en.parse("12.5.3"))
        XCTAssertNil(en.parse("1..5"))
        let id = CurrencyFormatter(currencyCode: "IDR", locale: idID)
        XCTAssertNil(id.parse("12,5,3"))
        XCTAssertNil(id.parse("1,,5"))
    }

    func testParseRejectsSignsAndInnerSpaces() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertNil(formatter.parse("-5"))
        XCTAssertNil(formatter.parse("+5"))
        XCTAssertNil(formatter.parse("1 000"))
    }

    func testFormatThenParseRoundTrips() {
        let usd = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        let value = dec("1234567.89")
        XCTAssertEqual(usd.parse(usd.plainString(from: value)), value)

        let idr = CurrencyFormatter(currencyCode: "IDR", locale: idID)
        let big = dec("123456789")
        XCTAssertEqual(idr.parse(idr.plainString(from: big)), big)
    }

    // MARK: Rounding and precision

    func testRoundingHalfAwayFromZeroUSD() {
        let formatter = CurrencyFormatter(currencyCode: "USD", locale: enUS)
        XCTAssertEqual(formatter.rounded(dec("1.005")), dec("1.01"))
        XCTAssertEqual(formatter.rounded(dec("1.004")), dec("1.00"))
        XCTAssertEqual(formatter.rounded(dec("-1.005")), dec("-1.01"))
        XCTAssertEqual(formatter.rounded(dec("2.675")), dec("2.68"))
    }

    func testRoundingHalfAwayFromZeroIDR() {
        let formatter = CurrencyFormatter(currencyCode: "IDR", locale: idID)
        XCTAssertEqual(formatter.rounded(dec("2.5")), dec("3"))
        XCTAssertEqual(formatter.rounded(dec("3.5")), dec("4"))
        XCTAssertEqual(formatter.rounded(dec("-2.5")), dec("-3"))
        XCTAssertEqual(formatter.rounded(dec("2.49")), dec("2"))
    }

    func testDecimalPrecisionHasNoBinaryDrift() {
        XCTAssertEqual(dec("0.1") + dec("0.2"), dec("0.3"))
        let sum = (1...10).reduce(Decimal.zero) { total, _ in total + dec("0.1") }
        XCTAssertEqual(sum, dec("1.0"))
        XCTAssertEqual(dec("19.99") * 3, dec("59.97"))
    }

    // MARK: Catalog

    func testCurrencyCatalogValidation() {
        XCTAssertTrue(CurrencyCatalog.isValid("IDR"))
        XCTAssertTrue(CurrencyCatalog.isValid("usd"))
        XCTAssertFalse(CurrencyCatalog.isValid("NOPE"))
        XCTAssertFalse(CurrencyCatalog.isValid(""))
        XCTAssertFalse(CurrencyCatalog.all(locale: enUS).isEmpty)
    }

    // MARK: InputValidator – amounts

    func testValidateAmountAcceptsValidValues() throws {
        XCTAssertEqual(try InputValidator.validateAmount(dec("1500"), currencyCode: "IDR"), dec("1500"))
        XCTAssertEqual(try InputValidator.validateAmount(dec("10.55"), currencyCode: "USD"), dec("10.55"))
        XCTAssertEqual(try InputValidator.validateAmount(dec("0.01"), currencyCode: "USD"), dec("0.01"))
        XCTAssertEqual(try InputValidator.validateAmount(InputValidator.maxAmount, currencyCode: "IDR"), InputValidator.maxAmount)
    }

    func testValidateAmountRejectsNilZeroAndNegative() {
        assertThrows(try InputValidator.validateAmount(nil, currencyCode: "IDR"), .invalidAmount)
        assertThrows(try InputValidator.validateAmount(0, currencyCode: "IDR"), .invalidAmount)
        assertThrows(try InputValidator.validateAmount(dec("-1"), currencyCode: "USD"), .invalidAmount)
    }

    func testValidateAmountRejectsTooLarge() {
        let tooBig = InputValidator.maxAmount + 1
        assertThrows(try InputValidator.validateAmount(tooBig, currencyCode: "IDR"), .amountTooLarge)
    }

    func testValidateAmountRejectsTooManyDecimals() {
        assertThrows(try InputValidator.validateAmount(dec("10.5"), currencyCode: "IDR"), .tooManyDecimals)
        assertThrows(try InputValidator.validateAmount(dec("10.555"), currencyCode: "USD"), .tooManyDecimals)
        assertThrows(try InputValidator.validateAmount(dec("0.001"), currencyCode: "USD"), .tooManyDecimals)
    }

    func testValidateOpeningBalanceAllowsZeroAndNegative() throws {
        XCTAssertEqual(try InputValidator.validateOpeningBalance(0, currencyCode: "IDR"), 0)
        XCTAssertEqual(try InputValidator.validateOpeningBalance(dec("-250.75"), currencyCode: "USD"), dec("-250.75"))
        assertThrows(try InputValidator.validateOpeningBalance(nil, currencyCode: "USD"), .invalidAmount)
        assertThrows(try InputValidator.validateOpeningBalance(-(InputValidator.maxAmount + 1), currencyCode: "IDR"), .amountTooLarge)
        assertThrows(try InputValidator.validateOpeningBalance(dec("1.5"), currencyCode: "IDR"), .tooManyDecimals)
    }

    // MARK: InputValidator – decimals/text/misc

    func testValidateNameTrimsAndRejectsEmptyOrLong() throws {
        XCTAssertEqual(try InputValidator.validateName("  Food \n"), "Food")
        XCTAssertThrowsError(try InputValidator.validateName("   ")) { error in
            XCTAssertEqual(error as? ValidationError, .emptyName)
        }
        XCTAssertThrowsError(try InputValidator.validateName(String(repeating: "a", count: 51))) { error in
            XCTAssertEqual(error as? ValidationError, .nameTooLong)
        }
        XCTAssertEqual(try InputValidator.validateName(String(repeating: "a", count: 50)).count, 50)
    }

    func testSanitizeRemovesBidiAndControlCharacters() {
        XCTAssertEqual(InputValidator.sanitize("a\u{202E}b\u{0007}c"), "abc")
        XCTAssertEqual(InputValidator.sanitize("line1\nline2"), "line1line2")
        XCTAssertEqual(InputValidator.sanitize("line1\nline2", allowNewlines: true), "line1\nline2")
    }

    func testValidateNoteLength() throws {
        XCTAssertEqual(try InputValidator.validateNote(String(repeating: "n", count: 200)).count, 200)
        XCTAssertThrowsError(try InputValidator.validateNote(String(repeating: "n", count: 201))) { error in
            XCTAssertEqual(error as? ValidationError, .noteTooLong)
        }
    }

    func testValidateColorHex() throws {
        XCTAssertEqual(try InputValidator.validateColorHex("ff9500"), "#FF9500")
        XCTAssertEqual(try InputValidator.validateColorHex("#00c7be"), "#00C7BE")
        XCTAssertThrowsError(try InputValidator.validateColorHex("#12345"))
        XCTAssertThrowsError(try InputValidator.validateColorHex("GGGGGG"))
    }

    func testValidatePasscode() throws {
        XCTAssertEqual(try InputValidator.validatePasscode("123456"), "123456")
        XCTAssertThrowsError(try InputValidator.validatePasscode("12345"))
        XCTAssertThrowsError(try InputValidator.validatePasscode("1234567"))
        XCTAssertThrowsError(try InputValidator.validatePasscode("12345a"))
    }

    func testValidateCurrencyUppercases() throws {
        XCTAssertEqual(try InputValidator.validateCurrency("idr"), "IDR")
        XCTAssertThrowsError(try InputValidator.validateCurrency("nope")) { error in
            XCTAssertEqual(error as? ValidationError, .invalidCurrency)
        }
    }

    func testValidateDates() throws {
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertNoThrow(try InputValidator.validateDates(start: start, end: nil))
        XCTAssertNoThrow(try InputValidator.validateDates(start: start, end: start))
        XCTAssertThrowsError(try InputValidator.validateDates(start: start, end: start.addingTimeInterval(-1))) { error in
            XCTAssertEqual(error as? ValidationError, .endBeforeStart)
        }
    }

    func testEditableStringProducesUngroupedLocaleDecimalDigitsAndRoundTrips() {
        let idrFormatter = CurrencyFormatter(currencyCode: "IDR", locale: Locale(identifier: "id_ID"))
        let idrEditable = idrFormatter.editableString(from: 1_250_000)
        XCTAssertEqual(idrEditable, "1250000")
        XCTAssertFalse(idrEditable.contains("."))
        XCTAssertEqual(idrFormatter.parse(idrEditable), 1_250_000)

        let usdEnFormatter = CurrencyFormatter(currencyCode: "USD", locale: Locale(identifier: "en_US"))
        let usdEnEditable = usdEnFormatter.editableString(from: dec("1234.50"))
        XCTAssertFalse(usdEnEditable.contains(","))
        XCTAssertTrue(usdEnEditable.contains("."))
        XCTAssertEqual(usdEnFormatter.parse(usdEnEditable), dec("1234.50"))

        let usdIdFormatter = CurrencyFormatter(currencyCode: "USD", locale: Locale(identifier: "id_ID"))
        let usdIdEditable = usdIdFormatter.editableString(from: dec("1234.50"))
        XCTAssertFalse(usdIdEditable.contains("."))
        XCTAssertTrue(usdIdEditable.contains(","))
        XCTAssertEqual(usdIdFormatter.parse(usdIdEditable), dec("1234.50"))
    }
}

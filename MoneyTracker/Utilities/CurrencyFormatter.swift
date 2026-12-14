import Foundation

/// Decimal-only, locale-aware money formatting and parsing.
///
/// Data-integrity decisions:
/// - No `Double` anywhere. Parsing goes `String → Decimal`; formatting goes
///   `Decimal → NSDecimalNumber → String`.
/// - Fraction digits come from our own table (not ICU) so results are deterministic
///   and unit-testable: zero-decimal currencies (IDR, JPY, …) show no cents.
/// - Rounding happens only here / in `rounded(_:)`, using banker-neutral
///   "plain" rounding (half away from zero) at the currency's precision.
struct CurrencyFormatter {
    let currencyCode: String
    let locale: Locale

    private static let zeroDecimalCurrencies: Set<String> = [
        "IDR", "JPY", "KRW", "VND", "CLP", "ISK", "UGX", "XAF", "XOF", "XPF", "PYG", "RWF"
    ]

    /// Number of minor-unit digits for a currency code.
    static func fractionDigits(for code: String) -> Int {
        zeroDecimalCurrencies.contains(code.uppercased()) ? 0 : 2
    }

    var fractionDigits: Int { Self.fractionDigits(for: currencyCode) }

    init(currencyCode: String = "IDR", locale: Locale = .current) {
        self.currencyCode = currencyCode.uppercased()
        self.locale = locale
    }

    // MARK: Formatter cache (battery / CPU)
    //
    // Building a NumberFormatter loads ICU locale data and is one of the most expensive
    // Foundation calls. Lists format an amount for every visible row on every redraw, so
    // formatters are built once per (locale, currency, style) and reused. They are never
    // mutated after creation, so sharing them is thread-safe; the dictionary is lock-guarded.
    private static let cacheLock = NSLock()
    private static var cache: [String: NumberFormatter] = [:]

    private func makeFormatter(style: NumberFormatter.Style) -> NumberFormatter {
        let key = "\(locale.identifier)|\(currencyCode)|\(style.rawValue)"
        Self.cacheLock.lock()
        defer { Self.cacheLock.unlock() }
        if let cached = Self.cache[key] { return cached }

        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = style
        if style == .currency { f.currencyCode = currencyCode }
        f.minimumFractionDigits = fractionDigits
        f.maximumFractionDigits = fractionDigits
        f.roundingMode = .halfUp
        f.generatesDecimalNumbers = true
        Self.cache[key] = f
        return f
    }

    /// e.g. "Rp1.500.000" (id_ID) or "$1,234.50" (en_US)
    func string(from value: Decimal) -> String {
        let f = makeFormatter(style: .currency)
        return f.string(from: value as NSDecimalNumber) ?? "\(value)"
    }

    /// Currency string prefixed with "+" / "−" for signed display.
    func signedString(from value: Decimal) -> String {
        let text = string(from: abs(value))
        if value > 0 { return "+" + text }
        if value < 0 { return "−" + text }
        return text
    }

    /// Plain grouped number without a currency symbol, for read-only display.
    func plainString(from value: Decimal) -> String {
        let f = makeFormatter(style: .decimal)
        return f.string(from: value as NSDecimalNumber) ?? "\(value)"
    }

    /// Ungrouped editable string using the locale's decimal separator (e.g. `"250000"` for IDR
    /// or `"1234.50"` / `"1234,50"` for USD) so `AmountField`'s 15-character cap is never
    /// consumed by grouping commas/dots when editing existing records.
    func editableString(from value: Decimal) -> String {
        let roundedValue = rounded(abs(value))
        var raw = NSDecimalNumber(decimal: roundedValue).stringValue
        let sep = locale.decimalSeparator ?? "."
        if fractionDigits > 0, sep != "." {
            raw = raw.replacingOccurrences(of: ".", with: sep)
        }
        return raw
    }

    /// Parses user-typed text using the locale's separators. Returns nil for anything
    /// that is not a clean number (letters, two decimal separators, etc.).
    func parse(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let grouping = locale.groupingSeparator ?? ","
        let decimalSep = locale.decimalSeparator ?? "."

        // Only digits and the two separators are allowed; reject everything else.
        let allowed = Set("0123456789" + grouping + decimalSep)
        guard trimmed.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard trimmed.filter({ String($0) == decimalSep }).count <= 1 else { return nil }

        let normalized = trimmed
            .replacingOccurrences(of: grouping, with: "")
            .replacingOccurrences(of: decimalSep, with: ".")
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Rounds to the currency's precision (half away from zero).
    func rounded(_ value: Decimal) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, fractionDigits, .plain)
        return output
    }
}

/// Currencies offered in the picker.
enum CurrencyCatalog {
    struct Item: Identifiable, Hashable {
        let code: String
        let name: String
        var id: String { code }
    }

    static let defaultCode = "IDR"

    static func all(locale: Locale = .current) -> [Item] {
        Locale.commonISOCurrencyCodes
            .map { code in
                Item(code: code, name: locale.localizedString(forCurrencyCode: code) ?? code)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func isValid(_ code: String) -> Bool {
        Locale.commonISOCurrencyCodes.contains(code.uppercased())
    }
}

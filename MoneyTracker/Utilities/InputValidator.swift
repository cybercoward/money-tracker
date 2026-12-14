import Foundation
import UIKit

/// Central input validation (OWASP MASVS-CODE: validate all input).
///
/// Every value that reaches SwiftData, CSV, or a notification goes through here:
/// text is sanitised (control / bidi-override characters removed, length-capped) and
/// numbers are range-checked. Error messages are generic and never echo the input.
enum ValidationError: LocalizedError, Equatable {
    case emptyName
    case nameTooLong
    case noteTooLong
    case invalidAmount
    case amountTooLarge
    case tooManyDecimals
    case invalidColor
    case invalidSymbol
    case invalidCurrency
    case invalidPasscode
    case endBeforeStart

    var errorDescription: String? {
        switch self {
        case .emptyName: String(localized: "validation.emptyName")
        case .nameTooLong: String(localized: "validation.nameTooLong")
        case .noteTooLong: String(localized: "validation.noteTooLong")
        case .invalidAmount: String(localized: "validation.invalidAmount")
        case .amountTooLarge: String(localized: "validation.amountTooLarge")
        case .tooManyDecimals: String(localized: "validation.tooManyDecimals")
        case .invalidColor: String(localized: "validation.invalidColor")
        case .invalidSymbol: String(localized: "validation.invalidSymbol")
        case .invalidCurrency: String(localized: "validation.invalidCurrency")
        case .invalidPasscode: String(localized: "validation.invalidPasscode")
        case .endBeforeStart: String(localized: "validation.endBeforeStart")
        }
    }
}

enum InputValidator {
    static let maxNameLength = 50
    static let maxNoteLength = 200
    static let passcodeLength = 6
    /// 999,999,999,999 — large enough for any IDR balance, small enough to avoid overflow in sums.
    static let maxAmount = Decimal(string: "999999999999")!

    // MARK: Text

    /// Removes control characters and Unicode bidi overrides (used for "Trojan Source"-style
    /// spoofing), trims whitespace. Newlines are kept only when `allowNewlines` is true.
    /// Pass `trim: false` for values bound live to a text field, so the user can still type
    /// a space between words; trim when the value is persisted.
    static func sanitize(_ text: String, allowNewlines: Bool = false, trim: Bool = true) -> String {
        let bidi: Set<UInt32> = [
            0x202A, 0x202B, 0x202C, 0x202D, 0x202E, // embeddings / overrides
            0x2066, 0x2067, 0x2068, 0x2069,         // isolates
            0x200E, 0x200F, 0x061C                  // marks
        ]
        let scalars = text.unicodeScalars.filter { scalar in
            if bidi.contains(scalar.value) { return false }
            if allowNewlines && scalar == "\n" { return true }
            return !CharacterSet.controlCharacters.contains(scalar)
                && !CharacterSet.newlines.contains(scalar)
        }
        var result = ""
        result.unicodeScalars.append(contentsOf: scalars)
        return trim ? result.trimmingCharacters(in: .whitespacesAndNewlines) : result
    }

    /// Validates a required name (account, category).
    static func validateName(_ raw: String) throws -> String {
        let clean = sanitize(raw)
        guard !clean.isEmpty else { throw ValidationError.emptyName }
        guard clean.count <= maxNameLength else { throw ValidationError.nameTooLong }
        return clean
    }

    /// Validates an optional note.
    static func validateNote(_ raw: String) throws -> String {
        let clean = sanitize(raw, allowNewlines: true)
        guard clean.count <= maxNoteLength else { throw ValidationError.noteTooLong }
        return clean
    }

    // MARK: Numbers

    /// Strictly positive, bounded, and no more decimals than the currency supports.
    static func validateAmount(_ value: Decimal?, currencyCode: String) throws -> Decimal {
        guard let value, value > 0 else { throw ValidationError.invalidAmount }
        guard value <= maxAmount else { throw ValidationError.amountTooLarge }
        let digits = CurrencyFormatter.fractionDigits(for: currencyCode)
        var input = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, digits, .plain)
        guard rounded == value else { throw ValidationError.tooManyDecimals }
        return value
    }

    /// Opening balance may be zero or negative (e.g. credit), but bounded.
    static func validateOpeningBalance(_ value: Decimal?, currencyCode: String) throws -> Decimal {
        guard let value else { throw ValidationError.invalidAmount }
        guard abs(value) <= maxAmount else { throw ValidationError.amountTooLarge }
        let digits = CurrencyFormatter.fractionDigits(for: currencyCode)
        var input = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, digits, .plain)
        guard rounded == value else { throw ValidationError.tooManyDecimals }
        return value
    }

    // MARK: Appearance

    /// `#RRGGBB` (the `#` is optional on input; output is always normalised with it).
    static func validateColorHex(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let hex = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard hex.count == 6, hex.allSatisfy({ $0.isHexDigit }) else {
            throw ValidationError.invalidColor
        }
        return "#" + hex.uppercased()
    }

    /// Must be a real SF Symbol so we never persist arbitrary strings as icon names.
    @MainActor
    static func validateSymbol(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.count <= 64,
              name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." }),
              UIImage(systemName: name) != nil
        else { throw ValidationError.invalidSymbol }
        return name
    }

    static func validateCurrency(_ raw: String) throws -> String {
        let code = raw.uppercased()
        guard CurrencyCatalog.isValid(code) else { throw ValidationError.invalidCurrency }
        return code
    }

    // MARK: Security

    /// App passcode: exactly 6 ASCII digits.
    static func validatePasscode(_ raw: String) throws -> String {
        guard raw.count == passcodeLength, raw.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw ValidationError.invalidPasscode
        }
        return raw
    }

    static func validateDates(start: Date, end: Date?, calendar: Calendar = .current) throws {
        if let end, calendar.startOfDay(for: end) < calendar.startOfDay(for: start) {
            throw ValidationError.endBeforeStart
        }
    }
}

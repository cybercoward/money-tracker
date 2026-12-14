import Foundation
import SwiftData

// MARK: - Errors

struct CSVRowError: Equatable {
    enum Reason: Equatable {
        case columnCount, badDate, badType, badAmount, badCurrency, badCategory, badAccount, badNote
    }
    let line: Int
    let reason: Reason
}

enum CSVError: LocalizedError, Equatable {
    case empty
    case fileTooLarge
    case tooManyRows
    case malformedQuotes
    case invalidHeader
    case invalidRows([CSVRowError])
    case tooManyNewEntities
    case saveFailed

    /// Messages are generic and carry line numbers only; they never echo file content.
    var errorDescription: String? {
        switch self {
        case .empty: String(localized: "csv.error.empty")
        case .fileTooLarge: String(localized: "csv.error.tooLarge")
        case .tooManyRows: String(localized: "csv.error.tooManyRows")
        case .malformedQuotes: String(localized: "csv.error.malformedQuotes")
        case .invalidHeader: String(localized: "csv.error.invalidHeader")
        case .tooManyNewEntities: String(localized: "csv.error.tooManyNew")
        case .saveFailed: String(localized: "csv.error.saveFailed")
        case .invalidRows(let errors):
            String(localized: "csv.error.invalidRows") + " " +
            errors.prefix(10).map { String($0.line) }.joined(separator: ", ")
        }
    }
}

struct ImportRow: Equatable {
    let date: Date
    let type: TransactionType
    let amount: Decimal
    let currency: String
    let categoryName: String
    let accountName: String
    let note: String
}

struct ImportPlan: Equatable {
    let rows: [ImportRow]
}

struct ImportSummary: Equatable {
    let imported: Int
    let skippedDuplicates: Int
}

// MARK: - Service

/// CSV export / import with strict, all-or-nothing validation.
///
/// Format (RFC 4180 style, UTF-8, CRLF): `date,type,amount,currency,category,account,note`
/// - `date` is `yyyy-MM-dd`, `amount` uses "." as the decimal separator regardless of locale.
///
/// Security decisions:
/// - Export neutralises CSV/formula injection: cells starting with `= + - @ TAB CR` get a
///   leading apostrophe so Excel/Sheets treat them as text. Import removes that apostrophe
///   again, so export → import round-trips exactly.
/// - Import is bounded (5 MB, 20 000 rows), validates every cell with `InputValidator`,
///   parses in a first pass (nothing touches the database) and writes in a single save.
/// - Re-importing the same file is idempotent: rows matching existing transactions are
///   skipped (multiset matching, so genuine same-day duplicates inside one file survive).
struct CSVService {
    static let header = ["date", "type", "amount", "currency", "category", "account", "note"]
    static let transferMarker = "[Transfer]"
    static let maxBytes = 5_000_000
    static let maxRows = 20_000
    static let maxNewEntities = 100

    private static let formulaTriggers: Set<Unicode.Scalar> = ["=", "+", "-", "@", "\t", "\r"]

    let timeZone: TimeZone

    init(timeZone: TimeZone = .current) {
        self.timeZone = timeZone
    }

    private func makeDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }

    // MARK: Export

    func export(_ transactions: [MoneyTransaction]) -> String {
        let formatter = makeDateFormatter()
        var lines = [Self.header.joined(separator: ",")]
        for tx in transactions.sorted(by: { $0.date < $1.date }) {
            let categoryField = tx.isTransfer ? Self.transferMarker : (tx.category?.displayName ?? "")
            let fields = [
                formatter.string(from: tx.date),
                tx.type.rawValue,
                "\(tx.amount)",
                tx.account?.currencyCode ?? "",
                categoryField,
                tx.account?.name ?? "",
                tx.note
            ]
            lines.append(fields.map(Self.escape).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// Prefixing `'` neutralises formula triggers (`= + - @ \t \r`).
    /// Also prefixes `'` when the field already starts with one-or-more `'` followed by a
    /// trigger so `escape` ↔ `unescapeFormulaGuard` is a lossless bijection for every string.
    private static func needsFormulaGuard(_ scalars: [Unicode.Scalar]) -> Bool {
        var idx = 0
        while idx < scalars.count && scalars[idx] == "'" { idx += 1 }
        return idx < scalars.count && formulaTriggers.contains(scalars[idx])
    }

    static func escape(_ field: String) -> String {
        var value = field
        if needsFormulaGuard(Array(value.unicodeScalars)) {
            value = "'" + value
        }
        let special: Set<Unicode.Scalar> = [",", "\"", "\n", "\r"]
        if value.unicodeScalars.contains(where: { special.contains($0) }) {
            value = "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    /// Reverses the formula-injection guard added by `escape`.
    static func unescapeFormulaGuard(_ field: String) -> String {
        let scalars = Array(field.unicodeScalars)
        if scalars.first == "'", needsFormulaGuard(Array(scalars.dropFirst())) {
            return String(String.UnicodeScalarView(scalars.dropFirst()))
        }
        return field
    }

    // MARK: Parse

    struct ParsedRows {
        let rows: [[String]]
        let lineNumbers: [Int]
    }

    /// RFC 4180 tokenizer: quoted fields, escaped quotes, embedded newlines, CRLF or LF.
    static func tokenize(_ text: String) throws -> ParsedRows {
        let scalars = Array(text.unicodeScalars)
        var rows: [[String]] = []
        var lines: [Int] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var line = 1
        var rowStartLine = 1
        var index = 0

        func endRow() throws {
            row.append(String(field))
            field = String.UnicodeScalarView()
            rows.append(row)
            lines.append(rowStartLine)
            row = []
            if rows.count > maxRows + 1 { throw CSVError.tooManyRows }
        }

        while index < scalars.count {
            let scalar = scalars[index]
            if inQuotes {
                if scalar == "\"" {
                    if index + 1 < scalars.count, scalars[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    if scalar == "\n" { line += 1 }
                    field.append(scalar)
                }
            } else {
                switch scalar {
                case "\"":
                    if field.isEmpty { inQuotes = true } else { field.append(scalar) }
                case ",":
                    row.append(String(field))
                    field = String.UnicodeScalarView()
                case "\r", "\n":
                    if scalar == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" { index += 1 }
                    try endRow()
                    line += 1
                    rowStartLine = line
                default:
                    field.append(scalar)
                }
            }
            index += 1
        }
        if inQuotes { throw CSVError.malformedQuotes }
        if !field.isEmpty || !row.isEmpty { try endRow() }
        return ParsedRows(rows: rows, lineNumbers: lines)
    }

    /// First pass: validates the entire file. Nothing is written to the database.
    func parse(_ data: Data) throws -> ImportPlan {
        guard data.count <= Self.maxBytes else { throw CSVError.fileTooLarge }
        guard var text = String(data: data, encoding: .utf8) else { throw CSVError.invalidHeader }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() } // Excel's BOM
        return try parse(text)
    }

    func parse(_ text: String) throws -> ImportPlan {
        let parsed = try Self.tokenize(text)
        guard let headerRow = parsed.rows.first else { throw CSVError.empty }
        let normalizedHeader = headerRow.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard normalizedHeader == Self.header else { throw CSVError.invalidHeader }

        let formatter = makeDateFormatter()
        var rows: [ImportRow] = []
        var errors: [CSVRowError] = []

        for (offset, fields) in parsed.rows.enumerated().dropFirst() {
            let lineNumber = parsed.lineNumbers[offset]
            if fields.count == 1, fields[0].trimmingCharacters(in: .whitespaces).isEmpty { continue }

            func fail(_ reason: CSVRowError.Reason) {
                if errors.count < 50 { errors.append(CSVRowError(line: lineNumber, reason: reason)) }
            }
            guard fields.count == Self.header.count else { fail(.columnCount); continue }

            guard let date = formatter.date(from: fields[0].trimmingCharacters(in: .whitespaces)) else {
                fail(.badDate); continue
            }
            guard let type = TransactionType(rawValue: fields[1].trimmingCharacters(in: .whitespaces).lowercased()) else {
                fail(.badType); continue
            }
            guard let currency = try? InputValidator.validateCurrency(fields[3].trimmingCharacters(in: .whitespaces)) else {
                fail(.badCurrency); continue
            }
            let amountText = fields[2].trimmingCharacters(in: .whitespaces)
            // Strict: digits with at most one ".", so "10abc" or "1e5" are rejected
            // (Decimal(string:) alone would accept a numeric prefix).
            guard amountText.range(of: #"^[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
                  let rawAmount = Decimal(string: amountText, locale: Locale(identifier: "en_US_POSIX")),
                  let amount = try? InputValidator.validateAmount(rawAmount, currencyCode: currency) else {
                fail(.badAmount); continue
            }

            let categoryText = Self.unescapeFormulaGuard(fields[4])
            var categoryName = ""
            if !InputValidator.sanitize(categoryText).isEmpty {
                guard let name = try? InputValidator.validateName(categoryText) else { fail(.badCategory); continue }
                categoryName = name
            }
            guard let accountName = try? InputValidator.validateName(Self.unescapeFormulaGuard(fields[5])) else {
                fail(.badAccount); continue
            }
            guard let note = try? InputValidator.validateNote(Self.unescapeFormulaGuard(fields[6])) else {
                fail(.badNote); continue
            }

            rows.append(ImportRow(
                date: date, type: type, amount: amount, currency: currency,
                categoryName: categoryName, accountName: accountName, note: note
            ))
        }

        guard errors.isEmpty else { throw CSVError.invalidRows(errors) }
        guard !rows.isEmpty else { throw CSVError.empty }
        return ImportPlan(rows: rows)
    }

    // MARK: Commit

    /// Second pass: writes the validated plan in one transaction. Rolls back on any failure.
    @MainActor
    func commit(_ plan: ImportPlan, into context: ModelContext) throws -> ImportSummary {
        let formatter = makeDateFormatter()
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let categories = try context.fetch(FetchDescriptor<Category>())
        let existing = try context.fetch(FetchDescriptor<MoneyTransaction>())

        var accountsByName: [String: Account] = [:]
        for account in accounts { accountsByName[account.name.lowercased()] = account }

        func categoryKey(_ name: String, _ kind: TransactionType) -> String {
            kind.rawValue + "|" + name.lowercased()
        }
        var categoriesByKey: [String: Category] = [:]
        var fallbacks: [TransactionType: Category] = [:]
        for category in categories {
            categoriesByKey[categoryKey(category.name, category.kind)] = category
            categoriesByKey[categoryKey(category.displayName, category.kind)] = category
            if category.isFallback { fallbacks[category.kind] = category }
        }

        func duplicateKey(_ date: Date, _ type: TransactionType, _ amount: Decimal,
                          _ account: String, _ category: String, _ note: String) -> String {
            [formatter.string(from: date), type.rawValue, "\(amount)",
             account.lowercased(), category.lowercased(), note].joined(separator: "\u{1F}")
        }
        var remainingDuplicates: [String: Int] = [:]
        for tx in existing {
            let catLabel = tx.isTransfer ? Self.transferMarker : (tx.category?.displayName ?? "")
            let key = duplicateKey(tx.date, tx.type, tx.amount, tx.account?.name ?? "", catLabel, tx.note)
            remainingDuplicates[key, default: 0] += 1
        }

        // Pairs opposite-leg `[Transfer]` rows sharing (date, currency, amount) on fresh imports.
        var pendingTransferPairs: [String: [(type: TransactionType, pairID: UUID)]] = [:]
        var newEntities = 0
        var imported = 0
        var skipped = 0

        do {
            for row in plan.rows {
                let isTransferRow = row.categoryName.caseInsensitiveCompare(Self.transferMarker) == .orderedSame
                var category: Category?
                if !isTransferRow {
                    if row.categoryName.isEmpty {
                        category = fallbacks[row.type]
                    } else {
                        let key = categoryKey(row.categoryName, row.type)
                        if let found = categoriesByKey[key] {
                            category = found
                        } else {
                            newEntities += 1
                            guard newEntities <= Self.maxNewEntities else { throw CSVError.tooManyNewEntities }
                            let created = Category(
                                name: row.categoryName, symbolName: "tag.fill",
                                colorHex: "#8E8E93", kind: row.type
                            )
                            context.insert(created)
                            categoriesByKey[key] = created
                            category = created
                        }
                    }
                }

                let dupCategoryLabel = isTransferRow ? Self.transferMarker : (category?.displayName ?? "")
                let duplicate = duplicateKey(row.date, row.type, row.amount, row.accountName,
                                             dupCategoryLabel, row.note)
                if let count = remainingDuplicates[duplicate], count > 0 {
                    remainingDuplicates[duplicate] = count - 1
                    skipped += 1
                    continue
                }

                let accountKey = row.accountName.lowercased()
                let account: Account
                if let found = accountsByName[accountKey] {
                    account = found
                } else {
                    newEntities += 1
                    guard newEntities <= Self.maxNewEntities else { throw CSVError.tooManyNewEntities }
                    account = Account(name: row.accountName, type: .bank, currencyCode: row.currency)
                    context.insert(account)
                    accountsByName[accountKey] = account
                }

                var assignedPairID: UUID?
                if isTransferRow {
                    let matchKey = "\(formatter.string(from: row.date))|\(row.currency)|\(row.amount)"
                    if var bucket = pendingTransferPairs[matchKey],
                       let idx = bucket.firstIndex(where: { $0.type != row.type }) {
                        assignedPairID = bucket.remove(at: idx).pairID
                        pendingTransferPairs[matchKey] = bucket
                    } else {
                        let freshPairID = UUID()
                        assignedPairID = freshPairID
                        pendingTransferPairs[matchKey, default: []].append((type: row.type, pairID: freshPairID))
                    }
                }

                context.insert(MoneyTransaction(
                    amount: row.amount, type: row.type, date: row.date, note: row.note,
                    account: account, category: category, transferPairID: assignedPairID
                ))
                imported += 1
            }
            try context.save()
        } catch let error as CSVError {
            context.rollback()
            throw error
        } catch {
            context.rollback()
            AppLogger.logFailure(AppLogger.csv, "CSV import save", error: error)
            throw CSVError.saveFailed
        }
        return ImportSummary(imported: imported, skippedDuplicates: skipped)
    }
}

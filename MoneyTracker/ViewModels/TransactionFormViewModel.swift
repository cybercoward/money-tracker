import Foundation
import Observation
import SwiftData

enum FormError: LocalizedError {
    case accountRequired
    case categoryRequired

    var errorDescription: String? {
        switch self {
        case .accountRequired: String(localized: "form.error.accountRequired")
        case .categoryRequired: String(localized: "form.error.categoryRequired")
        }
    }
}

/// State and validation for the add / edit transaction form.
@MainActor
@Observable
final class TransactionFormViewModel {
    enum Mode {
        case create
        case edit(MoneyTransaction)
    }

    let mode: Mode
    private let fallbackCurrency: String

    var type: TransactionType = .expense {
        didSet {
            if let category, category.kind != type { self.category = nil }
        }
    }
    var amountText = ""
    var date = Date()
    var note = ""
    var account: Account?
    var category: Category?
    var errorMessage: String?

    var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    /// Currency of the selected account (or the default currency before one is chosen).
    var currencyCode: String { account?.currencyCode ?? fallbackCurrency }
    var formatter: CurrencyFormatter { CurrencyFormatter(currencyCode: currencyCode) }

    init(mode: Mode, defaultAccount: Account? = nil, fallbackCurrency: String) {
        self.mode = mode
        self.fallbackCurrency = fallbackCurrency
        switch mode {
        case .create:
            self.account = defaultAccount
        case .edit(let transaction):
            self.account = transaction.account
            self.type = transaction.type
            self.category = transaction.category
            self.date = transaction.date
            self.note = transaction.note
            let currency = transaction.account?.currencyCode ?? fallbackCurrency
            self.amountText = CurrencyFormatter(currencyCode: currency).editableString(from: transaction.amount)
        }
    }

    /// Parsed amount for live display (nil while the text is empty or invalid).
    var parsedAmount: Decimal? { formatter.parse(amountText) }

    /// Validates and saves. Returns true on success; on failure `errorMessage` is set.
    func save(in context: ModelContext) -> Bool {
        do {
            guard let account else { throw FormError.accountRequired }
            guard let category else { throw FormError.categoryRequired }
            let amount = try InputValidator.validateAmount(parsedAmount, currencyCode: account.currencyCode)
            let cleanNote = try InputValidator.validateNote(note)

            switch mode {
            case .create:
                context.insert(MoneyTransaction(
                    amount: amount, type: type, date: date, note: cleanNote,
                    account: account, category: category
                ))
            case .edit(let transaction):
                transaction.amount = amount
                transaction.type = type
                transaction.date = date
                transaction.note = cleanNote
                transaction.account = account
                transaction.category = category
            }
            try context.save()
            errorMessage = nil
            return true
        } catch {
            if !(error is ValidationError || error is FormError) { context.rollback() }
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    /// Deletes the edited transaction (or both legs if it is a transfer).
    func delete(in context: ModelContext) -> Bool {
        guard case .edit(let transaction) = mode else { return false }
        do {
            try TransferService.deleteTransactionOrPair(transaction, in: context)
            return true
        } catch {
            context.rollback()
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }
}

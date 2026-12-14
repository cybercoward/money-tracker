import Foundation
import Observation
import SwiftData

/// State and validation for creating an account-to-account transfer.
@MainActor
@Observable
final class TransferFormViewModel {
    var sourceAccount: Account?
    var destinationAccount: Account?
    var amountText = ""
    var date = Date()
    var note = ""
    var errorMessage: String?

    private let fallbackCurrency: String

    init(accounts: [Account], fallbackCurrency: String) {
        self.fallbackCurrency = fallbackCurrency
        let active = accounts.filter { !$0.isArchived }
        self.sourceAccount = active.first
        self.destinationAccount = active.dropFirst().first { $0.currencyCode == active.first?.currencyCode }
            ?? active.dropFirst().first
    }

    var currencyCode: String { sourceAccount?.currencyCode ?? fallbackCurrency }
    var formatter: CurrencyFormatter { CurrencyFormatter(currencyCode: currencyCode) }
    var parsedAmount: Decimal? { formatter.parse(amountText) }

    func save(in context: ModelContext) -> Bool {
        do {
            _ = try TransferService.createTransfer(
                from: sourceAccount,
                to: destinationAccount,
                amount: parsedAmount,
                date: date,
                note: note,
                in: context
            )
            errorMessage = nil
            return true
        } catch {
            if !(error is ValidationError || error is TransferError) { context.rollback() }
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }
}

import Foundation
import Observation
import SwiftData

enum CatalogError: LocalizedError {
    case accountHasTransactions
    case defaultCategoryLocked
    case duplicateName

    var errorDescription: String? {
        switch self {
        case .accountHasTransactions: String(localized: "catalog.error.accountHasTransactions")
        case .defaultCategoryLocked: String(localized: "catalog.error.defaultCategoryLocked")
        case .duplicateName: String(localized: "catalog.error.duplicateName")
        }
    }
}

/// Create / edit / delete for accounts and categories, enforcing the integrity rules:
/// - An account with history cannot be deleted (archive it instead).
/// - Deleting a category first moves its transactions and recurring rules to the fallback
///   "Other" category of the same kind; its budgets are removed (cascade).
/// - Default categories cannot be deleted (they may be renamed/recoloured only via custom copies).
@MainActor
@Observable
final class CatalogViewModel {
    var errorMessage: String?

    // MARK: Accounts

    func saveAccount(
        existing: Account?,
        name: String,
        type: AccountType,
        openingBalanceText: String,
        currencyCode: String,
        allAccounts: [Account],
        in context: ModelContext
    ) -> Bool {
        do {
            let cleanName = try InputValidator.validateName(name)
            let currency = try InputValidator.validateCurrency(currencyCode)
            let formatter = CurrencyFormatter(currencyCode: currency)
            let trimmed = openingBalanceText.trimmingCharacters(in: .whitespaces)
            let parsed: Decimal? = trimmed.isEmpty ? 0 : parseSigned(trimmed, formatter: formatter)
            let opening = try InputValidator.validateOpeningBalance(parsed, currencyCode: currency)

            let clash = allAccounts.contains {
                $0.id != existing?.id && $0.name.localizedCaseInsensitiveCompare(cleanName) == .orderedSame
            }
            guard !clash else { throw CatalogError.duplicateName }

            if let existing {
                existing.name = cleanName
                existing.type = type
                existing.openingBalance = opening
                // Changing currency of an account with history would silently relabel amounts.
                if (existing.transactions ?? []).isEmpty { existing.currencyCode = currency }
            } else {
                context.insert(Account(name: cleanName, type: type, openingBalance: opening, currencyCode: currency))
            }
            try context.save()
            errorMessage = nil
            return true
        } catch {
            if !(error is ValidationError || error is CatalogError) { context.rollback() }
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    private func parseSigned(_ text: String, formatter: CurrencyFormatter) -> Decimal? {
        if text.hasPrefix("-") || text.hasPrefix("−") {
            return formatter.parse(String(text.dropFirst())).map { -$0 }
        }
        return formatter.parse(text)
    }

    func setArchived(_ account: Account, _ archived: Bool, in context: ModelContext) {
        account.isArchived = archived
        persist(context)
    }

    /// Only accounts without any transactions or recurring rules can be deleted.
    func deleteAccount(_ account: Account, in context: ModelContext) -> Bool {
        guard (account.transactions ?? []).isEmpty, (account.recurringRules ?? []).isEmpty else {
            errorMessage = CatalogError.accountHasTransactions.errorDescription
            return false
        }
        context.delete(account)
        return persist(context)
    }

    // MARK: Categories

    func saveCategory(
        existing: Category?,
        name: String,
        symbolName: String,
        colorHex: String,
        kind: TransactionType,
        allCategories: [Category],
        in context: ModelContext
    ) -> Bool {
        do {
            let cleanName = try InputValidator.validateName(name)
            let symbol = try InputValidator.validateSymbol(symbolName)
            let color = try InputValidator.validateColorHex(colorHex)

            let clash = allCategories.contains {
                $0.id != existing?.id && $0.kind == kind
                    && $0.displayName.localizedCaseInsensitiveCompare(cleanName) == .orderedSame
            }
            guard !clash else { throw CatalogError.duplicateName }

            if let existing {
                if existing.isDefault {
                    // Defaults keep their localized name and kind; only appearance is editable.
                    existing.symbolName = symbol
                    existing.colorHex = color
                } else {
                    existing.name = cleanName
                    existing.symbolName = symbol
                    existing.colorHex = color
                }
            } else {
                context.insert(Category(name: cleanName, symbolName: symbol, colorHex: color, kind: kind))
            }
            try context.save()
            errorMessage = nil
            return true
        } catch {
            if !(error is ValidationError || error is CatalogError) { context.rollback() }
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    func deleteCategory(_ category: Category, allCategories: [Category], in context: ModelContext) -> Bool {
        guard !category.isDefault else {
            errorMessage = CatalogError.defaultCategoryLocked.errorDescription
            return false
        }
        let fallback = allCategories.first { $0.localizationKey == Category.fallbackKey(for: category.kind) }
        for transaction in category.transactions ?? [] { transaction.category = fallback }
        for rule in category.recurringRules ?? [] { rule.category = fallback }
        context.delete(category)
        return persist(context)
    }

    @discardableResult
    private func persist(_ context: ModelContext) -> Bool {
        do {
            try context.save()
            errorMessage = nil
            return true
        } catch {
            context.rollback()
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }
}

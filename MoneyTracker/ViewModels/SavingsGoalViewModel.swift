import Foundation
import Observation
import SwiftData

/// Create, edit, contribute to, and delete personal savings goals.
@MainActor
@Observable
final class SavingsGoalViewModel {
    var errorMessage: String?

    func save(
        existing: SavingsGoal?,
        name: String,
        targetAmountText: String,
        savedAmountText: String,
        currencyCode: String,
        targetDate: Date?,
        symbolName: String,
        colorHex: String,
        note: String,
        in context: ModelContext
    ) -> Bool {
        do {
            let cleanName = try InputValidator.validateName(name)
            let currency = try InputValidator.validateCurrency(currencyCode)
            let formatter = CurrencyFormatter(currencyCode: currency)
            let target = try InputValidator.validateAmount(formatter.parse(targetAmountText), currencyCode: currency)

            let trimmedSaved = savedAmountText.trimmingCharacters(in: .whitespaces)
            let parsedSaved: Decimal? = trimmedSaved.isEmpty ? 0 : formatter.parse(trimmedSaved)
            let saved = try InputValidator.validateOpeningBalance(parsedSaved, currencyCode: currency)
            guard saved >= 0 else { throw ValidationError.invalidAmount }

            let symbol = try InputValidator.validateSymbol(symbolName)
            let color = try InputValidator.validateColorHex(colorHex)
            let cleanNote = try InputValidator.validateNote(note)

            if let existing {
                existing.name = cleanName
                existing.targetAmount = target
                existing.savedAmount = saved
                existing.currencyCode = currency
                existing.targetDate = targetDate
                existing.symbolName = symbol
                existing.colorHex = color
                existing.note = cleanNote
            } else {
                context.insert(SavingsGoal(
                    name: cleanName,
                    targetAmount: target,
                    savedAmount: saved,
                    currencyCode: currency,
                    targetDate: targetDate,
                    symbolName: symbol,
                    colorHex: color,
                    note: cleanNote
                ))
            }
            try context.save()
            errorMessage = nil
            return true
        } catch {
            if !(error is ValidationError) { context.rollback() }
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    /// Deposits (`isDeposit == true`) or withdraws (`isDeposit == false`) from a goal.
    func adjustSavedAmount(
        of goal: SavingsGoal,
        deltaText: String,
        isDeposit: Bool,
        in context: ModelContext
    ) -> Bool {
        do {
            let formatter = CurrencyFormatter(currencyCode: goal.currencyCode)
            let delta = try InputValidator.validateAmount(formatter.parse(deltaText), currencyCode: goal.currencyCode)
            let updated = isDeposit ? (goal.savedAmount + delta) : max(0, goal.savedAmount - delta)
            guard updated <= InputValidator.maxAmount else { throw ValidationError.amountTooLarge }
            goal.savedAmount = updated
            try context.save()
            errorMessage = nil
            return true
        } catch {
            if !(error is ValidationError) { context.rollback() }
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    func delete(_ goal: SavingsGoal, in context: ModelContext) -> Bool {
        context.delete(goal)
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

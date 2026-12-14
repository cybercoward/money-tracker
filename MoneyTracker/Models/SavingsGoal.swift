import Foundation
import SwiftData

/// A personal savings goal (e.g., Emergency Fund, Vacation, Gadget).
///
/// Data-integrity notes:
/// - All properties have default values so the model remains compatible with optional CloudKit sync.
/// - Amounts use `Decimal` exclusively (never `Double`).
@Model
final class SavingsGoal {
    var id: UUID = UUID()
    var name: String = ""
    var targetAmount: Decimal = 0
    var savedAmount: Decimal = 0
    var currencyCode: String = "IDR"
    var targetDate: Date?
    var symbolName: String = "star.fill"
    var colorHex: String = "#34C759"
    var note: String = ""
    var createdAt: Date = Date()

    var remainingAmount: Decimal {
        max(0, targetAmount - savedAmount)
    }

    var isCompleted: Bool {
        targetAmount > 0 && savedAmount >= targetAmount
    }

    /// Whole percentage achieved (0…100+), rounded down so 99.9% never displays 100% prematurely.
    var percentComplete: Int {
        guard targetAmount > 0 else { return 0 }
        var ratio = savedAmount * 100 / targetAmount
        var floored = Decimal()
        NSDecimalRound(&floored, &ratio, 0, .down)
        return max(0, NSDecimalNumber(decimal: floored).intValue)
    }

    /// Clamped 0…1 fraction for UI progress bars only.
    var progressFraction: Double {
        guard targetAmount > 0 else { return 0 }
        let raw = NSDecimalNumber(decimal: savedAmount / targetAmount).doubleValue
        return min(max(raw, 0), 1)
    }

    /// Suggested monthly contribution to hit `targetAmount` by `targetDate`.
    func suggestedMonthlyContribution(now: Date = Date(), calendar: Calendar = .current) -> Decimal? {
        guard let targetDate, remainingAmount > 0 else { return nil }
        let comps = calendar.dateComponents([.month, .day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: targetDate))
        let months = max(1, (comps.month ?? 0) + ((comps.day ?? 0) > 0 ? 1 : 0))
        guard targetDate > now else { return remainingAmount }
        return remainingAmount / Decimal(months)
    }

    init(
        name: String,
        targetAmount: Decimal,
        savedAmount: Decimal = 0,
        currencyCode: String = "IDR",
        targetDate: Date? = nil,
        symbolName: String = "star.fill",
        colorHex: String = "#34C759",
        note: String = ""
    ) {
        self.id = UUID()
        self.name = name
        self.targetAmount = targetAmount
        self.savedAmount = savedAmount
        self.currencyCode = currencyCode
        self.targetDate = targetDate
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.note = note
        self.createdAt = Date()
    }
}

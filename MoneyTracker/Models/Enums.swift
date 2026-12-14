import Foundation

/// Direction of money flow. Amounts are always stored positive; this decides the sign.
enum TransactionType: String, Codable, CaseIterable, Identifiable, Sendable {
    case income
    case expense

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .income: String(localized: "type.income")
        case .expense: String(localized: "type.expense")
        }
    }

    var symbolName: String {
        switch self {
        case .income: "arrow.down.circle.fill"
        case .expense: "arrow.up.circle.fill"
        }
    }
}

enum AccountType: String, Codable, CaseIterable, Identifiable, Sendable {
    case cash
    case bank
    case eWallet

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cash: String(localized: "account.type.cash")
        case .bank: String(localized: "account.type.bank")
        case .eWallet: String(localized: "account.type.ewallet")
        }
    }

    var symbolName: String {
        switch self {
        case .cash: "banknote.fill"
        case .bank: "building.columns.fill"
        case .eWallet: "iphone.gen3"
        }
    }
}

enum Frequency: String, Codable, CaseIterable, Identifiable, Sendable {
    case daily
    case weekly
    case monthly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .daily: String(localized: "frequency.daily")
        case .weekly: String(localized: "frequency.weekly")
        case .monthly: String(localized: "frequency.monthly")
        }
    }

    var calendarComponent: Calendar.Component {
        switch self {
        case .daily: .day
        case .weekly: .weekOfYear
        case .monthly: .month
        }
    }
}

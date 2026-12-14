import Foundation
import SwiftUI

/// Accent color themes personalized for MoneyTracker.
enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case emerald
    case ocean
    case indigo
    case amber
    case rose

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .emerald: String(localized: "theme.emerald")
        case .ocean: String(localized: "theme.ocean")
        case .indigo: String(localized: "theme.indigo")
        case .amber: String(localized: "theme.amber")
        case .rose: String(localized: "theme.rose")
        }
    }

    var hex: String {
        switch self {
        case .emerald: "#16A34A"
        case .ocean: "#0284C7"
        case .indigo: "#4F46E5"
        case .amber: "#D97706"
        case .rose: "#E11D48"
        }
    }

    var color: Color {
        Color(hex: hex)
    }
}

/// Time-of-day greeting, balance masking, and popular Indonesian / multi-currency wallet presets.
enum Personalization {
    static let defaultOwnerName = "William"

    struct WalletPreset: Identifiable, Sendable {
        let id: String
        let name: String
        let type: AccountType
        let currencyCode: String
    }

    /// Popular Indonesian banks and e-wallets for one-tap setup.
    static let walletPresets: [WalletPreset] = [
        WalletPreset(id: "bca", name: "BCA", type: .bank, currencyCode: "IDR"),
        WalletPreset(id: "mandiri", name: "Mandiri", type: .bank, currencyCode: "IDR"),
        WalletPreset(id: "gopay", name: "GoPay", type: .eWallet, currencyCode: "IDR"),
        WalletPreset(id: "ovo", name: "OVO", type: .eWallet, currencyCode: "IDR"),
        WalletPreset(id: "dana", name: "DANA", type: .eWallet, currencyCode: "IDR"),
        WalletPreset(id: "jago", name: "Bank Jago", type: .bank, currencyCode: "IDR")
    ]

    /// Localized time-of-day greeting personalized with the owner's display name.
    static func greeting(ownerName: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: now)
        let clean = InputValidator.sanitize(ownerName)
        if clean.isEmpty {
            switch hour {
            case 5..<12: return String(localized: "greeting.morning.plain")
            case 12..<18: return String(localized: "greeting.afternoon.plain")
            default: return String(localized: "greeting.evening.plain")
            }
        }
        switch hour {
        case 5..<12: return String(localized: "greeting.morning \(clean)")
        case 12..<18: return String(localized: "greeting.afternoon \(clean)")
        default: return String(localized: "greeting.evening \(clean)")
        }
    }

    /// Initials monogram (up to 2 letters) for the profile badge.
    static func initials(for ownerName: String) -> String {
        let parts = InputValidator.sanitize(ownerName)
            .split(separator: " ")
            .compactMap { $0.first.map(String.init) }
        let combined = parts.prefix(2).joined().uppercased()
        return combined.isEmpty ? "W" : combined
    }

    /// Formats an amount or masks it as `"IDR ••••••"` when Stealth Balance Mode is active.
    static func displayAmount(_ formatted: String, currencyCode: String, isHidden: Bool) -> String {
        isHidden ? "\(currencyCode.uppercased()) ••••••" : formatted
    }
}

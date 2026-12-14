import SwiftUI
import SwiftData

/// Circular category badge displaying an SF Symbol over a hex-tinted background.
struct CategoryIcon: View {
    let symbolName: String
    let colorHex: String
    let size: CGFloat

    init(symbolName: String, colorHex: String, size: CGFloat = 36) {
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.size = size
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(hex: colorHex))
            Image(systemName: symbolName)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Color {
    /// Parses `#RRGGBB` or `RRGGBB` safely, falling back to `.gray` on malformed input.
    init(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard cleaned.count == 6, let rgb = UInt64(cleaned, radix: 16) else {
            self = .gray
            return
        }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

#Preview {
    HStack(spacing: 16) {
        CategoryIcon(symbolName: "fork.knife", colorHex: "#FF9500")
        CategoryIcon(symbolName: "car.fill", colorHex: "#007AFF", size: 44)
        CategoryIcon(symbolName: "tag.fill", colorHex: "invalid", size: 32)
    }
    .padding()
    .modelContainer(SampleData.container)
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

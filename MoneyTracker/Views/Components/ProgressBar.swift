import SwiftUI
import SwiftData

/// Clamped `0...1` smooth capsule progress bar colored by `BudgetStatus`.
struct BudgetProgressBar: View {
    private let clampedFraction: Double
    private let status: BudgetStatus

    init(fraction: Double, status: BudgetStatus) {
        self.clampedFraction = min(max(fraction, 0), 1)
        self.status = status
    }

    private var barColor: Color {
        switch status {
        case .safe: .green
        case .warning: .orange
        case .exceeded: .red
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(.systemFill))
                Capsule()
                    .fill(barColor)
                    .frame(width: max(0, proxy.size.width * clampedFraction))
                    .animation(.easeInOut(duration: 0.25), value: clampedFraction)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 16) {
        BudgetProgressBar(fraction: 0.45, status: .safe)
        BudgetProgressBar(fraction: 0.85, status: .warning)
        BudgetProgressBar(fraction: 1.2, status: .exceeded)
    }
    .padding()
    .modelContainer(SampleData.container)
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

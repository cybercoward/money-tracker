import SwiftUI
import SwiftData

/// Ranked expense breakdown list with category icons, totals, percentages, and proportional bars.
struct CategoryBreakdownView: View {
    let slices: [CategorySlice]
    let currencyCode: String

    init(slices: [CategorySlice], currencyCode: String) {
        self.slices = slices
        self.currencyCode = currencyCode
    }

    private var formatter: CurrencyFormatter {
        CurrencyFormatter(currencyCode: currencyCode)
    }

    var body: some View {
        if slices.isEmpty {
            EmptyStateView(
                symbol: "chart.pie",
                title: "reports.breakdown.empty.title",
                message: "reports.breakdown.empty.message"
            )
            .frame(minHeight: 180)
        } else {
            VStack(spacing: 14) {
                ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                    breakdownRow(rank: index + 1, slice: slice)
                    if index < slices.count - 1 {
                        Divider()
                    }
                }
            }
        }
    }

    private func breakdownRow(rank: Int, slice: CategorySlice) -> some View {
        let clampedFraction = min(max(slice.fraction, 0), 1)
        let barColor = Color(hex: slice.colorHex)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                CategoryIcon(
                    symbolName: slice.symbolName,
                    colorHex: slice.colorHex,
                    size: 36
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("#\(rank)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Text(slice.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }

                    Text(percentText(for: clampedFraction))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer()

                Text(formatter.string(from: slice.total))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.systemFill))
                    if clampedFraction > 0 {
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(6, proxy.size.width * clampedFraction))
                    }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func percentText(for fraction: Double) -> String {
        let percent = Int((fraction * 100).rounded())
        if fraction > 0 && percent == 0 {
            return "<1%"
        }
        return "\(percent)%"
    }
}

#Preview("Category Breakdown") {
    let vm = ReportsViewModel()
    let slices = vm.breakdown(transactions: SampleData.transactions, currencyCode: SampleData.currencyCode)
    return CategoryBreakdownView(slices: slices, currencyCode: SampleData.currencyCode)
        .padding()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

#Preview("Empty Breakdown") {
    CategoryBreakdownView(slices: [], currencyCode: SampleData.currencyCode)
        .padding()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

import Charts
import SwiftData
import SwiftUI

/// Category expense breakdown rendered as a Swift Charts donut with center total and legend.
struct DonutChartView: View {
    let slices: [CategorySlice]
    let currencyCode: String

    init(slices: [CategorySlice], currencyCode: String) {
        self.slices = slices
        self.currencyCode = currencyCode
    }

    private var formatter: CurrencyFormatter {
        CurrencyFormatter(currencyCode: currencyCode)
    }

    private var totalExpense: Decimal {
        slices.reduce(Decimal.zero) { $0 + $1.total }
    }

    var body: some View {
        if slices.isEmpty {
            EmptyStateView(
                symbol: "chart.pie",
                title: "dashboard.chart.empty.title",
                message: "dashboard.chart.empty.message"
            )
            .frame(minHeight: 200)
        } else {
            VStack(spacing: 20) {
                ZStack {
                    Chart(slices) { slice in
                        SectorMark(
                            angle: .value(
                                "dashboard.chart.amount",
                                NSDecimalNumber(decimal: slice.total).doubleValue
                            ),
                            innerRadius: .ratio(0.62),
                            angularInset: 1.5
                        )
                        .cornerRadius(4)
                        .foregroundStyle(Color(hex: slice.colorHex))
                    }
                    .chartLegend(.hidden)
                    .frame(height: 210)
                    .accessibilityHidden(true)

                    VStack(spacing: 2) {
                        Text("dashboard.chart.total")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(formatter.string(from: totalExpense))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: 112)
                    .multilineTextAlignment(.center)
                    .accessibilityElement(children: .combine)
                }

                VStack(spacing: 12) {
                    ForEach(slices) { slice in
                        legendRow(for: slice)
                    }
                }
            }
        }
    }

    private func legendRow(for slice: CategorySlice) -> some View {
        let percent = Int((slice.fraction * 100).rounded())
        return HStack(spacing: 12) {
            CategoryIcon(
                symbolName: slice.symbolName,
                colorHex: slice.colorHex,
                size: 30
            )

            Text(slice.name)
                .font(.subheadline)
                .lineLimit(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(formatter.string(from: slice.total))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text("\(percent)%")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    let range = DateRange.containing(Date(), period: .month)
    let breakdown = BalanceService.expenseBreakdown(
        of: SampleData.transactions,
        in: range,
        currencyCode: SampleData.currencyCode
    )
    let slices = CategorySlice.make(from: breakdown)

    return DonutChartView(slices: slices, currencyCode: SampleData.currencyCode)
        .padding()
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

import SwiftUI
import SwiftData
import Charts

/// Grouped bar chart comparing income vs expense across report buckets.
struct TrendBarChart: View {
    let points: [TrendPoint]
    let period: ReportPeriod
    let currencyCode: String

    private struct BarEntry: Identifiable {
        let id: String
        let date: Date
        let series: String
        let amount: Double
    }

    init(points: [TrendPoint], period: ReportPeriod, currencyCode: String) {
        self.points = points
        self.period = period
        self.currencyCode = currencyCode
    }

    private var isAllZero: Bool {
        points.isEmpty || points.allSatisfy { $0.income == 0 && $0.expense == 0 }
    }

    private var dateUnit: Calendar.Component {
        switch period {
        case .week, .month: .day
        case .year: .month
        }
    }

    private var incomeLabel: String {
        String(localized: "type.income")
    }

    private var expenseLabel: String {
        String(localized: "type.expense")
    }

    private var entries: [BarEntry] {
        var result: [BarEntry] = []
        result.reserveCapacity(points.count * 2)
        for point in points {
            let stamp = String(point.date.timeIntervalSince1970)
            result.append(
                BarEntry(
                    id: "\(stamp)-income",
                    date: point.date,
                    series: incomeLabel,
                    amount: point.incomeValue
                )
            )
            result.append(
                BarEntry(
                    id: "\(stamp)-expense",
                    date: point.date,
                    series: expenseLabel,
                    amount: point.expenseValue
                )
            )
        }
        return result
    }

    private var accessibilitySummary: String {
        let formatter = CurrencyFormatter(currencyCode: currencyCode)
        let totalIncome = points.reduce(Decimal.zero) { $0 + $1.income }
        let totalExpense = points.reduce(Decimal.zero) { $0 + $1.expense }
        let incomeText = formatter.string(from: totalIncome)
        let expenseText = formatter.string(from: totalExpense)
        return String(localized: "reports.trend.accessibility.summary \(incomeText) \(expenseText)")
    }

    var body: some View {
        if isAllZero {
            EmptyStateView(
                symbol: "chart.bar.xaxis",
                title: "reports.trend.empty.title",
                message: "reports.trend.empty.message"
            )
            .frame(minHeight: 200)
        } else {
            Chart(entries) { entry in
                BarMark(
                    x: .value("reports.trend.axis.date", entry.date, unit: dateUnit),
                    y: .value("reports.trend.axis.amount", entry.amount)
                )
                .foregroundStyle(by: .value("reports.trend.axis.series", entry.series))
                .position(by: .value("reports.trend.axis.series", entry.series))
                .cornerRadius(3)
            }
            .chartForegroundStyleScale([
                incomeLabel: Color.green,
                expenseLabel: Color.orange
            ])
            .chartLegend(position: .top, alignment: .leading)
            .chartXAxis {
                switch period {
                case .week:
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
                    }
                case .month:
                    AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day())
                    }
                case .year:
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    if let amount = value.as(Double.self) {
                        AxisValueLabel {
                            Text(amount.formatted(.number.notation(.compactName)))
                                .font(.caption2)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .frame(height: 230)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("reports.trend.accessibility.label"))
            .accessibilityValue(Text(accessibilitySummary))
        }
    }
}

#Preview("Monthly Trend") {
    let vm = ReportsViewModel()
    let points = vm.trend(transactions: SampleData.transactions, currencyCode: SampleData.currencyCode)
    return TrendBarChart(points: points, period: .month, currencyCode: SampleData.currencyCode)
        .padding()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

#Preview("Empty Trend") {
    TrendBarChart(points: [], period: .month, currencyCode: SampleData.currencyCode)
        .padding()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

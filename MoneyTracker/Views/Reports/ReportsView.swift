import SwiftUI
import SwiftData

/// Financial reports, KPI dashboard, offline intelligence insights, trend chart, and category breakdown.
@MainActor
struct ReportsView: View {
    @Environment(AppEnvironment.self) private var environment

    @Query private var accounts: [Account]
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query private var recurringRules: [RecurringRule]

    @State private var viewModel = ReportsViewModel()

    init() {}

    private let kpiColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var currencyCode: String {
        environment.settings.currencyCode
    }

    private var formatter: CurrencyFormatter {
        CurrencyFormatter(currencyCode: currencyCode)
    }

    var body: some View {
        let now = Date()
        let calendar = Calendar.current
        let currentRange = viewModel.range(now: now, calendar: calendar)
        let summary = viewModel.summary(
            transactions: transactions,
            currencyCode: currencyCode,
            now: now,
            calendar: calendar
        )
        let trendPoints = viewModel.trend(
            transactions: transactions,
            currencyCode: currencyCode,
            now: now,
            calendar: calendar
        )
        let slices = viewModel.breakdown(
            transactions: transactions,
            currencyCode: currencyCode,
            now: now,
            calendar: calendar
        )
        let insights = InsightsService.evaluate(
            accounts: accounts,
            transactions: transactions,
            recurringRules: recurringRules,
            in: currentRange,
            currencyCode: currencyCode,
            now: now,
            calendar: calendar
        )

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    periodHeader

                    kpiGrid(summary: summary)

                    trendCard(points: trendPoints)

                    insightsCard(insights: insights)

                    breakdownCard(slices: slices)
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 84)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("tab.reports")
        }
    }

    // MARK: - Period Controls

    private var periodHeader: some View {
        VStack(spacing: 12) {
            Picker("reports.period.picker", selection: $viewModel.period) {
                ForEach(ReportPeriod.allCases) { period in
                    Text(period.displayName).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: viewModel.period) { _, _ in
                Haptics.selection()
            }

            HStack {
                Button {
                    viewModel.offset -= 1
                    Haptics.selection()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("reports.period.previous"))

                Spacer()

                Text(viewModel.title())
                    .font(.headline)
                    .multilineTextAlignment(.center)

                Spacer()

                Button {
                    guard viewModel.canGoForward else { return }
                    viewModel.offset += 1
                    Haptics.selection()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .disabled(!viewModel.canGoForward)
                .accessibilityLabel(Text("reports.period.next"))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
        }
    }

    // MARK: - KPI Grid

    private func kpiGrid(summary: ReportSummary) -> some View {
        let isBalancesHidden = environment.settings.areBalancesHidden

        return LazyVGrid(columns: kpiColumns, spacing: 12) {
            kpiCard(
                title: "type.income",
                symbol: "arrow.down.circle.fill",
                symbolColor: .green,
                value: Personalization.displayAmount(
                    formatter.string(from: summary.income),
                    currencyCode: currencyCode,
                    isHidden: isBalancesHidden
                ),
                valueColor: .primary,
                isPrivacySensitive: true
            )

            kpiCard(
                title: "type.expense",
                symbol: "arrow.up.circle.fill",
                symbolColor: .orange,
                value: Personalization.displayAmount(
                    formatter.string(from: summary.expense),
                    currencyCode: currencyCode,
                    isHidden: isBalancesHidden
                ),
                valueColor: .primary,
                isPrivacySensitive: true
            )

            kpiCard(
                title: "reports.kpi.net.cashflow",
                symbol: "plus.forwardslash.minus",
                symbolColor: summary.net >= 0 ? .green : .red,
                value: Personalization.displayAmount(
                    formatter.signedString(from: summary.net),
                    currencyCode: currencyCode,
                    isHidden: isBalancesHidden
                ),
                valueColor: summary.net >= 0 ? .green : .red,
                isPrivacySensitive: true
            )

            kpiCard(
                title: "reports.kpi.daily.average",
                symbol: "calendar.day.timeline.left",
                symbolColor: .blue,
                value: Personalization.displayAmount(
                    formatter.string(from: summary.dailyAverageExpense),
                    currencyCode: currencyCode,
                    isHidden: isBalancesHidden
                ),
                valueColor: .primary,
                isPrivacySensitive: true
            )

            kpiCard(
                title: "reports.kpi.savings.rate",
                symbol: "percent",
                symbolColor: .teal,
                value: savingsRateText(summary.savingsRatePercent),
                valueColor: savingsRateColor(summary.savingsRatePercent)
            )

            expenseChangeCard(changePercent: summary.expenseChangePercent)
        }
    }

    private func kpiCard(
        title: LocalizedStringKey,
        symbol: String,
        symbolColor: Color,
        value: String,
        valueColor: Color,
        isPrivacySensitive: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(symbolColor)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if isPrivacySensitive {
                Text(value)
                    .font(.subheadline.bold())
                    .foregroundStyle(valueColor)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .privacySensitive()
            } else {
                Text(value)
                    .font(.subheadline.bold())
                    .foregroundStyle(valueColor)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .accessibilityElement(children: .combine)
    }

    private func expenseChangeCard(changePercent: Int?) -> some View {
        let descriptor = expenseChangeDescriptor(changePercent)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "chart.line.flattrend.xyaxis")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.purple)
                Text("reports.kpi.vs.previous")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                if let arrow = descriptor.symbol {
                    Image(systemName: arrow)
                        .font(.caption.bold())
                }
                Text(descriptor.text)
                    .font(.subheadline.bold())
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(descriptor.color)
            .background(
                Capsule()
                    .fill(descriptor.color.opacity(0.14))
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: - Financial Intelligence

    private func insightsCard(insights: FinancialHealthInsights) -> some View {
        let isBalancesHidden = environment.settings.areBalancesHidden

        return VStack(alignment: .leading, spacing: 14) {
            Label("reports.insights.title", systemImage: "sparkles")
                .font(.headline)

            VStack(spacing: 12) {
                insightRow(
                    symbol: "repeat.circle.fill",
                    tint: .indigo,
                    title: "reports.insights.recurring.commitment",
                    value: Personalization.displayAmount(
                        formatter.string(from: insights.monthlyRecurringCommitment),
                        currencyCode: currencyCode,
                        isHidden: isBalancesHidden
                    ),
                    isPrivacySensitive: true
                )

                Divider()

                insightRow(
                    symbol: "speedometer",
                    tint: paceColor(insights.spendingPacePercent),
                    title: "reports.insights.spending.pace",
                    value: paceText(insights.spendingPacePercent),
                    valueColor: paceColor(insights.spendingPacePercent)
                )

                Divider()

                insightRow(
                    symbol: "lifepreserver.fill",
                    tint: .green,
                    title: "reports.insights.emergency.runway",
                    value: runwayText(insights.emergencyRunwayMonths)
                )

                Divider()

                insightRow(
                    symbol: "calendar.badge.exclamationmark",
                    tint: .orange,
                    title: "reports.insights.highest.weekday",
                    value: weekdayText(insights.highestSpendingWeekday)
                )

                Divider()

                insightRow(
                    symbol: "flame.fill",
                    tint: .red,
                    title: "reports.insights.largest.expense",
                    value: largestExpenseText(
                        amount: insights.largestExpenseAmount,
                        isHidden: isBalancesHidden
                    ),
                    subtitle: insights.largestExpenseAmount != nil ? insights.largestExpenseCategory : nil,
                    isPrivacySensitive: insights.largestExpenseAmount != nil
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func insightRow(
        symbol: String,
        tint: Color,
        title: LocalizedStringKey,
        value: String,
        valueColor: Color = .primary,
        subtitle: String? = nil,
        isPrivacySensitive: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            if isPrivacySensitive {
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(valueColor)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .privacySensitive()
            } else {
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(valueColor)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Chart & Breakdown Cards

    private func trendCard(points: [TrendPoint]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("reports.trend.title")
                .font(.headline)

            TrendBarChart(
                points: points,
                period: viewModel.period,
                currencyCode: currencyCode
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func breakdownCard(slices: [CategorySlice]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("reports.breakdown.title")
                .font(.headline)

            CategoryBreakdownView(
                slices: slices,
                currencyCode: currencyCode
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    // MARK: - Formatting Helpers

    private func savingsRateText(_ percent: Int?) -> String {
        guard let percent else { return "—" }
        return "\(percent)%"
    }

    private func savingsRateColor(_ percent: Int?) -> Color {
        guard let percent else { return .secondary }
        return percent >= 0 ? .green : .red
    }

    private func expenseChangeDescriptor(_ change: Int?) -> (symbol: String?, text: String, color: Color) {
        guard let change else {
            return (nil, "—", .secondary)
        }
        if change > 0 {
            return ("arrow.up.right", "+\(change)%", .red)
        } else if change < 0 {
            return ("arrow.down.right", "−\(abs(change))%", .green)
        } else {
            return ("minus", "0%", .secondary)
        }
    }

    private func paceText(_ pace: Int?) -> String {
        guard let pace else { return "—" }
        return "\(pace)%"
    }

    private func paceColor(_ pace: Int?) -> Color {
        guard let pace else { return .secondary }
        if pace > 105 { return .orange }
        if pace <= 95 { return .green }
        return .blue
    }

    private static let runwayFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 1
        return f
    }()

    private func runwayText(_ months: Decimal?) -> String {
        guard let months else { return "—" }
        let formatted = Self.runwayFormatter.string(from: months as NSDecimalNumber) ?? "\(months)"
        return String(localized: "reports.insights.runway.months \(formatted)")
    }

    private func weekdayText(_ weekday: Int?) -> String {
        guard let weekday else { return "—" }
        let symbols = Calendar.current.weekdaySymbols
        let index = weekday - 1
        guard symbols.indices.contains(index) else { return "—" }
        return symbols[index]
    }

    private func largestExpenseText(amount: Decimal?, isHidden: Bool) -> String {
        guard let amount else { return "—" }
        return Personalization.displayAmount(
            formatter.string(from: amount),
            currencyCode: currencyCode,
            isHidden: isHidden
        )
    }
}

#Preview("Reports") {
    ReportsView()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

#Preview("Reports Empty") {
    ReportsView()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.makeEmptyContainer())
}

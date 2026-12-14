import SwiftData
import SwiftUI

/// Main overview screen: total balance, monthly cashflow, financial pulse, savings goals, expense donut, and recent activity.
@MainActor
struct DashboardView: View {
    @Environment(AppEnvironment.self) private var environment

    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query private var recurringRules: [RecurringRule]
    @Query(sort: \SavingsGoal.createdAt) private var savingsGoals: [SavingsGoal]

    @State private var viewModel = DashboardViewModel()
    @State private var showTransferSheet = false

    init() {}

    private var currencyCode: String {
        environment.settings.currencyCode
    }

    private var formatter: CurrencyFormatter {
        environment.formatter
    }

    var body: some View {
        let currentRange = viewModel.range()
        let snapshot = viewModel.snapshot(
            accounts: accounts,
            transactions: transactions,
            currencyCode: currencyCode
        )
        let insights = InsightsService.evaluate(
            accounts: accounts,
            transactions: transactions,
            recurringRules: recurringRules,
            in: currentRange,
            currencyCode: currencyCode
        )

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    balanceHeroCard(snapshot: snapshot)
                    monthSelectorHeader(range: currentRange)
                    cashflowSummaryRow(snapshot: snapshot)
                    financialPulseStrip(insights: insights)

                    if !savingsGoals.isEmpty {
                        savingsGoalsCard
                    }

                    expenseBreakdownCard(slices: snapshot.slices)
                    RecentTransactionsView(transactions: snapshot.recent)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("dashboard.title")
            .sheet(isPresented: $showTransferSheet) {
                TransferFormView()
            }
        }
    }

    // MARK: - Balance Hero Card

    private func balanceHeroCard(snapshot: DashboardSnapshot) -> some View {
        let themeColor = environment.settings.appTheme.color
        let isBalancesHidden = environment.settings.areBalancesHidden

        return VStack(alignment: .leading, spacing: 14) {
            Text(Personalization.greeting(ownerName: environment.settings.ownerName))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.9))

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("dashboard.totalBalance")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))

                    Text(
                        Personalization.displayAmount(
                            formatter.string(from: snapshot.balance),
                            currencyCode: currencyCode,
                            isHidden: isBalancesHidden
                        )
                    )
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .privacySensitive()
                }

                Spacer(minLength: 12)

                HStack(spacing: 8) {
                    Button {
                        Haptics.selection()
                        environment.settings.areBalancesHidden.toggle()
                    } label: {
                        Image(systemName: isBalancesHidden ? "eye.slash.fill" : "eye.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(.white.opacity(0.2)))
                    }
                    .accessibilityLabel(Text("personalization.stealth.toggle"))

                    Button {
                        Haptics.tap()
                        showTransferSheet = true
                    } label: {
                        Label("transfer.action", systemImage: "arrow.left.arrow.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(.white.opacity(0.2)))
                    }
                    .accessibilityHint(Text("transfer.action.hint"))
                }
            }

            if snapshot.hasOtherCurrencies {
                Label("dashboard.otherCurrencies.footnote", systemImage: "info.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.88))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [themeColor, themeColor.opacity(0.78)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .accessibilityElement(children: .contain)
    }

    // MARK: - Month Selector & Income / Expense Cards

    private func monthSelectorHeader(range: DateRange) -> some View {
        HStack {
            Button {
                Haptics.selection()
                viewModel.monthOffset -= 1
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color(.secondarySystemGroupedBackground)))
            }
            .accessibilityLabel(Text("dashboard.month.previous"))

            Spacer()

            Text(range.start.formatted(.dateTime.month(.wide).year()))
                .font(.headline)

            Spacer()

            Button {
                Haptics.selection()
                viewModel.monthOffset += 1
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color(.secondarySystemGroupedBackground)))
            }
            .disabled(!viewModel.canGoForward)
            .opacity(viewModel.canGoForward ? 1 : 0.35)
            .accessibilityLabel(Text("dashboard.month.next"))
        }
    }

    private func cashflowSummaryRow(snapshot: DashboardSnapshot) -> some View {
        let isBalancesHidden = environment.settings.areBalancesHidden

        return HStack(spacing: 12) {
            summaryMetricCard(
                title: "type.income",
                amount: Personalization.displayAmount(
                    formatter.string(from: snapshot.income),
                    currencyCode: currencyCode,
                    isHidden: isBalancesHidden
                ),
                symbol: "arrow.down.circle.fill",
                tint: .green
            )

            summaryMetricCard(
                title: "type.expense",
                amount: Personalization.displayAmount(
                    formatter.string(from: snapshot.expense),
                    currencyCode: currencyCode,
                    isHidden: isBalancesHidden
                ),
                symbol: "arrow.up.circle.fill",
                tint: .red
            )
        }
    }

    private func summaryMetricCard(
        title: LocalizedStringKey,
        amount: String,
        symbol: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Text(amount)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .privacySensitive()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: - Financial Pulse Strip

    private func financialPulseStrip(insights: FinancialHealthInsights) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("dashboard.pulse.title")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    pacePill(pacePercent: insights.spendingPacePercent)
                    runwayPill(months: insights.emergencyRunwayMonths)
                    recurringPill(commitment: insights.monthlyRecurringCommitment)
                }
            }
        }
    }

    private func pacePill(pacePercent: Int?) -> some View {
        let valueText: String
        let tint: Color
        if let pacePercent {
            valueText = "\(pacePercent)%"
            tint = pacePercent <= 100 ? .green : .orange
        } else {
            valueText = "—"
            tint = .secondary
        }
        return pulsePill(
            icon: "gauge.with.dots.needle.50percent",
            title: "dashboard.pulse.pace",
            value: valueText,
            tint: tint
        )
    }

    private func runwayPill(months: Decimal?) -> some View {
        let valueText: String
        let tint: Color
        if let months {
            let formatted = NSDecimalNumber(decimal: months).stringValue
            valueText = "\(formatted) " + String(localized: "dashboard.pulse.monthsUnit")
            tint = months >= 3 ? .green : .orange
        } else {
            valueText = "—"
            tint = .secondary
        }
        return pulsePill(
            icon: "shield.lefthalf.filled",
            title: "dashboard.pulse.runway",
            value: valueText,
            tint: tint
        )
    }

    private func recurringPill(commitment: Decimal) -> some View {
        pulsePill(
            icon: "arrow.clockwise.circle.fill",
            title: "dashboard.pulse.recurring",
            value: Personalization.displayAmount(
                formatter.string(from: commitment),
                currencyCode: currencyCode,
                isHidden: environment.settings.areBalancesHidden
            ),
            tint: .blue
        )
    }

    private func pulsePill(
        icon: String,
        title: LocalizedStringKey,
        value: String,
        tint: Color
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(Circle().fill(tint.opacity(0.14)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: - Savings Goals Mini-Progress Card

    private var displayedGoals: [SavingsGoal] {
        let active = savingsGoals.filter { !$0.isCompleted }
        let source = active.isEmpty ? savingsGoals : active
        return Array(source.prefix(3))
    }

    private var savingsGoalsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("dashboard.goals.title")
                .font(.headline)

            VStack(spacing: 14) {
                ForEach(displayedGoals) { goal in
                    savingsGoalRow(goal)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func savingsGoalRow(_ goal: SavingsGoal) -> some View {
        let goalFormatter = CurrencyFormatter(currencyCode: goal.currencyCode)
        let isHidden = environment.settings.areBalancesHidden
        let savedText = Personalization.displayAmount(
            goalFormatter.string(from: goal.savedAmount),
            currencyCode: goal.currencyCode,
            isHidden: isHidden
        )
        let targetText = Personalization.displayAmount(
            goalFormatter.string(from: goal.targetAmount),
            currencyCode: goal.currencyCode,
            isHidden: isHidden
        )
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CategoryIcon(
                    symbolName: goal.symbolName,
                    colorHex: goal.colorHex,
                    size: 32
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    Text("\(savedText) / \(targetText)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .privacySensitive()
                }

                Spacer(minLength: 8)

                Text("\(goal.percentComplete)%")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: goal.colorHex))
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.systemFill))
                    Capsule()
                        .fill(Color(hex: goal.colorHex))
                        .frame(width: max(0, proxy.size.width * goal.progressFraction))
                        .animation(.easeInOut(duration: 0.25), value: goal.progressFraction)
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Expense Breakdown Card

    private func expenseBreakdownCard(slices: [CategorySlice]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("dashboard.breakdown.title")
                .font(.headline)

            DonutChartView(slices: slices, currencyCode: currencyCode)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }
}

#Preview {
    DashboardView()
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

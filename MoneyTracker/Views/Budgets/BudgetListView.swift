import SwiftUI
import SwiftData

/// Monthly category budgets and personal savings goals hub.
@MainActor
struct BudgetListView: View {
    private enum Segment: String, CaseIterable, Identifiable {
        case monthly
        case goals

        var id: String { rawValue }
    }

    private struct EvaluatedBudget: Identifiable {
        let budget: Budget
        let progress: BudgetProgress
        var id: UUID { budget.id }
    }

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    @Query private var allBudgets: [Budget]
    @Query private var transactions: [MoneyTransaction]

    @State private var viewModel = BudgetViewModel()
    @State private var segment: Segment = .monthly
    @State private var selectedYear: Int
    @State private var selectedMonth: Int
    @State private var isNotificationAuthorized = true

    @State private var showAddBudget = false
    @State private var showAddGoal = false
    @State private var editingBudget: Budget?
    @State private var budgetPendingDelete: Budget?

    init() {
        let current = Calendar.current.yearAndMonth(of: Date())
        _selectedYear = State(initialValue: current.year)
        _selectedMonth = State(initialValue: current.month)
    }

    private var currencyCode: String {
        environment.settings.currencyCode
    }

    private var formatter: CurrencyFormatter {
        CurrencyFormatter(currencyCode: currencyCode)
    }

    private var selectedMonthDate: Date {
        DateRange.month(year: selectedYear, month: selectedMonth).start
    }

    private var formattedMonthYear: String {
        selectedMonthDate.formatted(.dateTime.month(.wide).year())
    }

    private var evaluatedBudgets: [EvaluatedBudget] {
        let filtered = allBudgets.filter { $0.year == selectedYear && $0.month == selectedMonth }
        return filtered
            .map { budget in
                EvaluatedBudget(
                    budget: budget,
                    progress: BudgetService.progress(
                        for: budget,
                        transactions: transactions,
                        currencyCode: environment.settings.currencyCode
                    )
                )
            }
            .sorted { lhs, rhs in
                if lhs.progress.status != rhs.progress.status {
                    return lhs.progress.status > rhs.progress.status
                }
                if lhs.progress.percent != rhs.progress.percent {
                    return lhs.progress.percent > rhs.progress.percent
                }
                let lhsName = lhs.budget.category?.displayName ?? ""
                let rhsName = rhs.budget.category?.displayName ?? ""
                return lhsName.localizedCaseInsensitiveCompare(rhsName) == .orderedAscending
            }
    }

    private var hasCopyablePreviousMonthBudgets: Bool {
        let calendar = Calendar.current
        let prevDate = calendar.date(byAdding: .month, value: -1, to: selectedMonthDate) ?? selectedMonthDate
        let (prevYear, prevMonth) = calendar.yearAndMonth(of: prevDate)
        let currentCategoryIDs = Set(
            allBudgets
                .filter { $0.year == selectedYear && $0.month == selectedMonth }
                .compactMap { $0.category?.id }
        )
        return allBudgets.contains { budget in
            guard budget.year == prevYear,
                  budget.month == prevMonth,
                  let categoryID = budget.category?.id else { return false }
            return !currentCategoryIDs.contains(categoryID)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("budgets.segment.picker", selection: $segment) {
                    Text("budgets.segment.monthly").tag(Segment.monthly)
                    Text("budgets.segment.goals").tag(Segment.goals)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch segment {
                case .monthly:
                    monthlyBudgetsContent
                case .goals:
                    SavingsGoalsView(showAddGoal: $showAddGoal)
                }
            }
            .navigationTitle("tab.budgets")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if segment == .monthly {
                        Button {
                            copyFromPreviousMonth()
                        } label: {
                            Label("budgets.action.copy.previous", systemImage: "doc.on.doc")
                        }
                        .disabled(!hasCopyablePreviousMonthBudgets)
                    }

                    Button {
                        if segment == .monthly {
                            showAddBudget = true
                        } else {
                            showAddGoal = true
                        }
                    } label: {
                        Label(
                            segment == .monthly
                                ? LocalizedStringKey("budgets.action.add")
                                : LocalizedStringKey("goals.action.add"),
                            systemImage: "plus"
                        )
                    }
                }
            }
            .sheet(isPresented: $showAddBudget) {
                BudgetFormView(existing: nil, year: selectedYear, month: selectedMonth)
            }
            .sheet(item: $editingBudget) { budget in
                BudgetFormView(existing: budget, year: budget.year, month: budget.month)
            }
            .confirmationDialog(
                "budgets.delete.confirm.title",
                isPresented: Binding(
                    get: { budgetPendingDelete != nil },
                    set: { if !$0 { budgetPendingDelete = nil } }
                ),
                titleVisibility: .visible,
                presenting: budgetPendingDelete
            ) { budget in
                Button("action.delete", role: .destructive) {
                    if viewModel.delete(budget, in: context) {
                        Haptics.tap()
                        Task {
                            await environment.afterDataChange(context: context)
                        }
                    } else {
                        Haptics.error()
                    }
                    budgetPendingDelete = nil
                }
                Button("action.cancel", role: .cancel) {
                    budgetPendingDelete = nil
                }
            } message: { budget in
                let name = budget.category?.displayName ?? String(localized: "category.uncategorized")
                Text("budgets.delete.confirm.message \(name)")
            }
            .task {
                await refreshNotificationAuthorization()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await refreshNotificationAuthorization() }
                }
            }
            .onChange(of: environment.settings.areBudgetNotificationsEnabled) { _, _ in
                Task { await refreshNotificationAuthorization() }
            }
        }
    }

    // MARK: - Monthly Budgets Content

    private var monthlyBudgetsContent: some View {
        VStack(spacing: 0) {
            monthNavigationBar

            if evaluatedBudgets.isEmpty {
                VStack(spacing: 12) {
                    if shouldShowNotificationBanner {
                        notificationAuthorizationBanner
                            .padding(.horizontal)
                            .padding(.top, 8)
                    }

                    EmptyStateView(
                        symbol: "target",
                        title: "budgets.empty.title",
                        message: "budgets.empty.message",
                        actionTitle: "budgets.empty.action"
                    ) {
                        showAddBudget = true
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                List {
                    if shouldShowNotificationBanner {
                        Section {
                            notificationAuthorizationBanner
                        }
                    }

                    if let errorMessage = viewModel.errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        monthlySummaryCard
                    }

                    Section("budgets.list.categories.section") {
                        ForEach(evaluatedBudgets) { item in
                            budgetRow(for: item)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button {
                                        budgetPendingDelete = item.budget
                                    } label: {
                                        Label("action.delete", systemImage: "trash")
                                    }
                                    .tint(.red)

                                    Button {
                                        editingBudget = item.budget
                                    } label: {
                                        Label("action.edit", systemImage: "pencil")
                                    }
                                    .tint(.blue)
                                }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: 72)
                }
            }
        }
    }

    private var monthNavigationBar: some View {
        HStack {
            Button {
                shiftMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("budgets.month.previous"))

            Spacer()

            Text(formattedMonthYear)
                .font(.headline)

            Spacer()

            Button {
                shiftMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("budgets.month.next"))
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(Color(.systemBackground))
    }

    private var shouldShowNotificationBanner: Bool {
        environment.settings.areBudgetNotificationsEnabled && !isNotificationAuthorized
    }

    private var notificationAuthorizationBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell.badge.slash.fill")
                .font(.title3)
                .foregroundStyle(.orange)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                Text("budgets.notifications.banner.title")
                    .font(.subheadline.weight(.semibold))
                Text("budgets.notifications.banner.message")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("budgets.notifications.banner.action") {
                    Task {
                        isNotificationAuthorized = await environment.notifications.requestAuthorization()
                    }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private var monthlySummaryCard: some View {
        let totalLimit = evaluatedBudgets.reduce(Decimal.zero) { $0 + $1.progress.limit }
        let totalSpent = evaluatedBudgets.reduce(Decimal.zero) { $0 + $1.progress.spent }
        let remaining = totalLimit - totalSpent
        let isBalancesHidden = environment.settings.areBalancesHidden
        let spentDisplay = Personalization.displayAmount(
            formatter.string(from: totalSpent),
            currencyCode: currencyCode,
            isHidden: isBalancesHidden
        )
        let limitDisplay = Personalization.displayAmount(
            formatter.string(from: totalLimit),
            currencyCode: currencyCode,
            isHidden: isBalancesHidden
        )
        let remainingDisplay = Personalization.displayAmount(
            formatter.string(from: remaining),
            currencyCode: currencyCode,
            isHidden: isBalancesHidden
        )
        let overDisplay = Personalization.displayAmount(
            formatter.string(from: abs(remaining)),
            currencyCode: currencyCode,
            isHidden: isBalancesHidden
        )
        let overallStatus = BudgetService.status(spent: totalSpent, limit: totalLimit)
        let overallFraction: Double = totalLimit > 0
            ? min(max(NSDecimalNumber(decimal: totalSpent / totalLimit).doubleValue, 0), 1)
            : 0
        let overallPercent: Int = {
            guard totalLimit > 0 else { return 0 }
            var ratio = totalSpent * 100 / totalLimit
            var floored = Decimal()
            NSDecimalRound(&floored, &ratio, 0, .down)
            return NSDecimalNumber(decimal: floored).intValue
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("budgets.summary.total.spent")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(spentDisplay)
                        .font(.title2.bold())
                        .monospacedDigit()
                        .privacySensitive()
                    Text("budgets.summary.of.limit \(limitDisplay)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .privacySensitive()
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(overallPercent)%")
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(statusColor(overallStatus))

                    if remaining >= 0 {
                        Text("budgets.remaining \(remainingDisplay)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .privacySensitive()
                    } else {
                        Text("budgets.over \(overDisplay)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                            .monospacedDigit()
                            .privacySensitive()
                    }
                }
            }

            BudgetProgressBar(fraction: overallFraction, status: overallStatus)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func budgetRow(for item: EvaluatedBudget) -> some View {
        let category = item.budget.category
        let progress = item.progress
        let categoryName = category?.displayName ?? String(localized: "category.uncategorized")
        let symbolName = category?.symbolName ?? "tag.fill"
        let colorHex = category?.colorHex ?? "#8E8E93"

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CategoryIcon(symbolName: symbolName, colorHex: colorHex, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text(categoryName)
                        .font(.headline)
                        .lineLimit(1)

                    Text("\(formatter.string(from: progress.spent)) / \(formatter.string(from: progress.limit))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(progress.percent)%")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(statusColor(progress.status))
                        .monospacedDigit()

                    if progress.remaining >= 0 {
                        Text("budgets.remaining \(formatter.string(from: progress.remaining))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("budgets.over \(formatter.string(from: abs(progress.remaining)))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                            .monospacedDigit()
                    }
                }
            }

            BudgetProgressBar(fraction: progress.fraction, status: progress.status)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Actions & Helpers

    private func shiftMonth(by delta: Int) {
        let calendar = Calendar.current
        guard let target = calendar.date(byAdding: .month, value: delta, to: selectedMonthDate) else { return }
        let updated = calendar.yearAndMonth(of: target)
        selectedYear = updated.year
        selectedMonth = updated.month
        Haptics.selection()
    }

    private func copyFromPreviousMonth() {
        let created = viewModel.copyPreviousMonth(
            toYear: selectedYear,
            month: selectedMonth,
            allBudgets: allBudgets,
            in: context
        )
        if created > 0 {
            Haptics.success()
            Task {
                await environment.afterDataChange(context: context)
            }
        } else {
            Haptics.tap()
        }
    }

    private func refreshNotificationAuthorization() async {
        guard environment.settings.areBudgetNotificationsEnabled else {
            isNotificationAuthorized = true
            return
        }
        isNotificationAuthorized = await environment.notifications.isAuthorized()
    }

    private func statusColor(_ status: BudgetStatus) -> Color {
        switch status {
        case .safe: .green
        case .warning: .orange
        case .exceeded: .red
        }
    }
}

#Preview("Budgets & Goals") {
    BudgetListView()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

#Preview("Budgets Empty") {
    BudgetListView()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.makeEmptyContainer())
}

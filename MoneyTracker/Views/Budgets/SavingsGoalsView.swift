import SwiftUI
import SwiftData

/// Embeddable list and summary of personal savings goals with quick deposit/withdraw actions.
@MainActor
struct SavingsGoalsView: View {
    private let externalShowAddGoal: Binding<Bool>?

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context

    @Query(sort: \SavingsGoal.createdAt, order: .reverse) private var goals: [SavingsGoal]

    @State private var viewModel = SavingsGoalViewModel()
    @State private var internalShowAddGoal = false
    @State private var editingGoal: SavingsGoal?
    @State private var goalPendingDelete: SavingsGoal?
    @State private var activeAdjustment: GoalAdjustmentRequest?

    init(showAddGoal: Binding<Bool>? = nil) {
        self.externalShowAddGoal = showAddGoal
    }

    private var showCreateSheet: Binding<Bool> {
        externalShowAddGoal ?? $internalShowAddGoal
    }

    private var currencyCode: String {
        environment.settings.currencyCode
    }

    private var currentCurrencyGoals: [SavingsGoal] {
        goals.filter { $0.currencyCode == currencyCode }
    }

    private var totalSavedInCurrentCurrency: Decimal {
        currentCurrencyGoals.reduce(Decimal.zero) { $0 + $1.savedAmount }
    }

    private var totalTargetInCurrentCurrency: Decimal {
        currentCurrencyGoals.reduce(Decimal.zero) { $0 + $1.targetAmount }
    }

    private var completedGoalsCount: Int {
        goals.filter(\.isCompleted).count
    }

    var body: some View {
        Group {
            if goals.isEmpty {
                EmptyStateView(
                    symbol: "flag.checkered",
                    title: "goals.empty.title",
                    message: "goals.empty.message",
                    actionTitle: "goals.empty.action"
                ) {
                    showCreateSheet.wrappedValue = true
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        summaryCard
                    }

                    if let errorMessage = viewModel.errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    Section("goals.list.section") {
                        ForEach(goals) { goal in
                            goalRow(for: goal)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button {
                                        goalPendingDelete = goal
                                    } label: {
                                        Label("action.delete", systemImage: "trash")
                                    }
                                    .tint(.red)

                                    Button {
                                        editingGoal = goal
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
        .sheet(isPresented: showCreateSheet) {
            SavingsGoalFormView(existing: nil)
        }
        .sheet(item: $editingGoal) { goal in
            SavingsGoalFormView(existing: goal)
        }
        .sheet(item: $activeAdjustment) { request in
            GoalAdjustmentSheet(goal: request.goal, initialIsDeposit: request.isDeposit)
        }
        .confirmationDialog(
            "goals.delete.confirm.title",
            isPresented: Binding(
                get: { goalPendingDelete != nil },
                set: { if !$0 { goalPendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: goalPendingDelete
        ) { goal in
            Button("action.delete", role: .destructive) {
                if viewModel.delete(goal, in: context) {
                    Haptics.tap()
                } else {
                    Haptics.error()
                }
                goalPendingDelete = nil
            }
            Button("action.cancel", role: .cancel) {
                goalPendingDelete = nil
            }
        } message: { goal in
            Text("goals.delete.confirm.message \(goal.name)")
        }
    }

    private var summaryCard: some View {
        let formatter = CurrencyFormatter(currencyCode: currencyCode)
        let isBalancesHidden = environment.settings.areBalancesHidden
        let savedDisplay = Personalization.displayAmount(
            formatter.string(from: totalSavedInCurrentCurrency),
            currencyCode: currencyCode,
            isHidden: isBalancesHidden
        )
        let targetDisplay = Personalization.displayAmount(
            formatter.string(from: totalTargetInCurrentCurrency),
            currencyCode: currencyCode,
            isHidden: isBalancesHidden
        )
        let overallFraction: Double = totalTargetInCurrentCurrency > 0
            ? min(
                max(
                    NSDecimalNumber(decimal: totalSavedInCurrentCurrency / totalTargetInCurrentCurrency).doubleValue,
                    0
                ),
                1
            )
            : 0

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("goals.summary.total.saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(savedDisplay)
                        .font(.title2.bold())
                        .monospacedDigit()
                        .privacySensitive()
                    if totalTargetInCurrentCurrency > 0 {
                        Text("goals.summary.of.target \(targetDisplay)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .privacySensitive()
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("goals.summary.completed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        Text("\(completedGoalsCount) / \(goals.count)")
                            .font(.headline)
                            .monospacedDigit()
                    }
                }
            }

            GoalProgressBar(fraction: overallFraction, color: .green)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func goalRow(for goal: SavingsGoal) -> some View {
        let formatter = CurrencyFormatter(currencyCode: goal.currencyCode)
        let accent = Color(hex: goal.colorHex)
        let suggestedMonthly = goal.suggestedMonthlyContribution()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CategoryIcon(symbolName: goal.symbolName, colorHex: goal.colorHex, size: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.name)
                        .font(.headline)
                        .lineLimit(1)
                    if !goal.note.isEmpty {
                        Text(goal.note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    if goal.isCompleted {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                    }
                    Text("\(goal.percentComplete)%")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(goal.isCompleted ? Color.green : accent)
                .background(
                    Capsule()
                        .fill((goal.isCompleted ? Color.green : accent).opacity(0.15))
                )
            }

            HStack {
                Text(formatter.string(from: goal.savedAmount))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text("goals.row.of \(formatter.string(from: goal.targetAmount))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                if goal.isCompleted {
                    Text("goals.row.completed")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                } else {
                    Text("goals.row.remaining \(formatter.string(from: goal.remainingAmount))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            GoalProgressBar(fraction: goal.progressFraction, color: accent)

            if goal.targetDate != nil || suggestedMonthly != nil {
                HStack(spacing: 8) {
                    if let targetDate = goal.targetDate {
                        Label(
                            targetDate.formatted(.dateTime.day().month(.abbreviated).year()),
                            systemImage: "calendar"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let monthly = suggestedMonthly {
                        Text("goals.row.suggested.monthly \(formatter.string(from: monthly))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    activeAdjustment = GoalAdjustmentRequest(goal: goal, isDeposit: true)
                } label: {
                    Label("goals.action.deposit", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.green)

                Button {
                    activeAdjustment = GoalAdjustmentRequest(goal: goal, isDeposit: false)
                } label: {
                    Label("goals.action.withdraw", systemImage: "minus")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.orange)
                .disabled(goal.savedAmount <= 0)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Supporting Views

private struct GoalAdjustmentRequest: Identifiable {
    let goal: SavingsGoal
    let isDeposit: Bool

    var id: String {
        "\(goal.id.uuidString)-\(isDeposit ? "in" : "out")"
    }
}

@MainActor
private struct GoalProgressBar: View {
    let fraction: Double
    let color: Color

    private var clamped: Double {
        min(max(fraction, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(.systemFill))
                if clamped > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(8, proxy.size.width * clamped))
                }
            }
        }
        .frame(height: 8)
        .animation(.easeInOut(duration: 0.25), value: clamped)
        .accessibilityHidden(true)
    }
}

@MainActor
private struct GoalAdjustmentSheet: View {
    let goal: SavingsGoal

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = SavingsGoalViewModel()
    @State private var isDeposit: Bool
    @State private var amountText = ""

    init(goal: SavingsGoal, initialIsDeposit: Bool) {
        self.goal = goal
        _isDeposit = State(initialValue: initialIsDeposit)
    }

    private var formatter: CurrencyFormatter {
        CurrencyFormatter(currencyCode: goal.currencyCode)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        CategoryIcon(symbolName: goal.symbolName, colorHex: goal.colorHex, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(goal.name)
                                .font(.headline)
                            Text(
                                "\(formatter.string(from: goal.savedAmount)) / \(formatter.string(from: goal.targetAmount))"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        }
                    }
                }

                Section {
                    Picker("goals.adjust.mode", selection: $isDeposit) {
                        Text("goals.action.deposit").tag(true)
                        Text("goals.action.withdraw").tag(false)
                    }
                    .pickerStyle(.segmented)

                    AmountField(text: $amountText, currencyCode: goal.currencyCode)
                } header: {
                    Text(
                        isDeposit
                            ? LocalizedStringKey("goals.adjust.deposit.header")
                            : LocalizedStringKey("goals.adjust.withdraw.header")
                    )
                }

                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(
                isDeposit
                    ? LocalizedStringKey("goals.adjust.deposit.title")
                    : LocalizedStringKey("goals.adjust.withdraw.title")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        applyAdjustment()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func applyAdjustment() {
        let ok = viewModel.adjustSavedAmount(
            of: goal,
            deltaText: amountText,
            isDeposit: isDeposit,
            in: context
        )
        if ok {
            if goal.isCompleted {
                Haptics.success()
            } else {
                Haptics.tap()
            }
            dismiss()
        } else {
            Haptics.error()
        }
    }
}

#Preview("Savings Goals") {
    NavigationStack {
        SavingsGoalsView()
            .navigationTitle("tab.budgets")
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

#Preview("Savings Goals Empty") {
    NavigationStack {
        SavingsGoalsView()
            .navigationTitle("tab.budgets")
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.makeEmptyContainer())
}

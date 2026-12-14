import SwiftUI
import SwiftData

/// Lists active and paused/completed recurring transaction rules with pause/resume, edit, and delete actions.
@MainActor
struct RecurringView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context

    @Query(sort: \RecurringRule.createdAt, order: .reverse) private var rules: [RecurringRule]

    @State private var viewModel = RecurringViewModel()
    @State private var showCreateSheet = false
    @State private var editingRule: RecurringRule?
    @State private var rulePendingDelete: RecurringRule?

    init() {}

    private var activeRules: [RecurringRule] {
        rules.filter { $0.isActive && $0.nextDueDate() != nil }
    }

    private var inactiveRules: [RecurringRule] {
        rules.filter { !$0.isActive || $0.nextDueDate() == nil }
    }

    var body: some View {
        Group {
            if rules.isEmpty {
                EmptyStateView(
                    symbol: "repeat.circle",
                    title: "recurring.empty.title",
                    message: "recurring.empty.message",
                    actionTitle: "recurring.action.add"
                ) {
                    showCreateSheet = true
                }
            } else {
                List {
                    if !activeRules.isEmpty {
                        Section("recurring.section.active") {
                            ForEach(activeRules) { rule in
                                ruleRow(rule)
                            }
                        }
                    }

                    if !inactiveRules.isEmpty {
                        Section("recurring.section.inactive") {
                            ForEach(inactiveRules) { rule in
                                ruleRow(rule)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("settings.recurring")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showCreateSheet = true
                } label: {
                    Label("recurring.action.add", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            RecurringFormView(existing: nil)
        }
        .sheet(item: $editingRule) { rule in
            RecurringFormView(existing: rule)
        }
        .confirmationDialog(
            "recurring.delete.confirm.title",
            isPresented: Binding(
                get: { rulePendingDelete != nil },
                set: { if !$0 { rulePendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("action.delete", role: .destructive) {
                if let rule = rulePendingDelete {
                    if viewModel.delete(rule, in: context) {
                        Haptics.success()
                    } else {
                        Haptics.error()
                    }
                    rulePendingDelete = nil
                }
            }
            Button("action.cancel", role: .cancel) {
                rulePendingDelete = nil
            }
        } message: {
            Text("recurring.delete.confirm.message")
        }
        .alert(
            "recurring.error.title",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )
        ) {
            Button("action.ok", role: .cancel) {
                viewModel.errorMessage = nil
            }
        } message: {
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
            }
        }
    }

    // MARK: - Row

    private func ruleRow(_ rule: RecurringRule) -> some View {
        let currency = rule.account?.currencyCode ?? environment.settings.currencyCode
        let formatter = environment.formatter(for: currency)
        let signedValue = rule.type == .income ? rule.amount : -rule.amount
        let amountString = formatter.signedString(from: signedValue)
        let nextDue = rule.nextDueDate()
        let isCompleted = nextDue == nil
        let categoryName = rule.category?.displayName ?? String(localized: "category.uncategorized")
        let accountName = rule.account?.name ?? "—"
        let titleText = rule.note.isEmpty ? categoryName : rule.note

        return Button {
            editingRule = rule
        } label: {
            HStack(spacing: 12) {
                CategoryIcon(
                    symbolName: rule.category?.symbolName ?? "repeat",
                    colorHex: rule.category?.colorHex ?? "#8E8E93",
                    size: 38
                )
                .opacity(rule.isActive && !isCompleted ? 1 : 0.55)

                VStack(alignment: .leading, spacing: 3) {
                    Text(titleText)
                        .font(.body.weight(.medium))
                        .foregroundStyle(rule.isActive && !isCompleted ? .primary : .secondary)
                        .lineLimit(1)

                    Text("\(accountName) • \(categoryName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(rule.frequency.displayName)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.14), in: Capsule())

                        if let nextDue {
                            if rule.isActive {
                                Text("recurring.nextdue \(nextDue.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption2)
                            } else {
                                Text("recurring.status.paused")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                            }
                        } else {
                            Text("recurring.status.completed")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Text(amountString)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(
                        rule.type == .income
                            ? Color.green
                            : (rule.isActive && !isCompleted ? Color.primary : Color.secondary)
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                rulePendingDelete = rule
            } label: {
                Label("action.delete", systemImage: "trash")
            }

            if nextDue != nil {
                Button {
                    let shouldActivate = !rule.isActive
                    viewModel.setActive(rule, shouldActivate, in: context)
                    Haptics.selection()
                    if shouldActivate {
                        Task {
                            await environment.refresh(context: context)
                        }
                    }
                } label: {
                    Label(
                        rule.isActive
                            ? LocalizedStringKey("recurring.action.pause")
                            : LocalizedStringKey("recurring.action.resume"),
                        systemImage: rule.isActive ? "pause.circle" : "play.circle"
                    )
                }
                .tint(.orange)
            }

            Button {
                editingRule = rule
            } label: {
                Label("action.edit", systemImage: "pencil")
            }
            .tint(.blue)
        }
    }
}

#Preview {
    NavigationStack {
        RecurringView()
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

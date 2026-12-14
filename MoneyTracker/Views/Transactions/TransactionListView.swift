import SwiftData
import SwiftUI

/// Searchable, filterable chronological transaction ledger grouped by day.
@MainActor
struct TransactionListView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context

    @Query(sort: \MoneyTransaction.date, order: .reverse)
    private var transactions: [MoneyTransaction]

    @State private var viewModel = TransactionListViewModel()
    @State private var showFilterSheet = false
    @State private var showTransferSheet = false
    @State private var editingTransaction: MoneyTransaction?
    @State private var pendingDelete: MoneyTransaction?

    init() {}

    private var currencyCode: String {
        environment.settings.currencyCode
    }

    private var formatter: CurrencyFormatter {
        environment.formatter
    }

    var body: some View {
        let groups = viewModel.grouped(transactions)

        NavigationStack {
            Group {
                if transactions.isEmpty {
                    EmptyStateView(
                        symbol: "tray",
                        title: "transactions.empty.title",
                        message: "transactions.empty.message"
                    )
                } else if groups.isEmpty {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "transactions.noResults.title",
                        message: "transactions.noResults.message",
                        actionTitle: "transactions.resetFilters"
                    ) {
                        Haptics.selection()
                        viewModel.resetFilters()
                    }
                } else {
                    transactionList(groups: groups)
                }
            }
            .navigationTitle("transactions.title")
            .searchable(
                text: $viewModel.filter.text,
                prompt: Text("transactions.search.prompt")
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.tap()
                        showTransferSheet = true
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                    }
                    .accessibilityLabel(Text("transfer.action"))
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.tap()
                        showFilterSheet = true
                    } label: {
                        filterIcon
                    }
                    .accessibilityLabel(Text("filter.title"))
                    .accessibilityValue(
                        Text(
                            viewModel.filter.hasAdvancedFilters
                                ? LocalizedStringKey("filter.status.active")
                                : LocalizedStringKey("filter.status.inactive")
                        )
                    )
                }
            }
            .sheet(isPresented: $showFilterSheet) {
                FilterSheet(
                    filter: $viewModel.filter,
                    currencyCode: currencyCode
                )
            }
            .sheet(isPresented: $showTransferSheet) {
                TransferFormView()
            }
            .sheet(item: $editingTransaction) { transaction in
                TransactionFormView(mode: .edit(transaction))
            }
            .confirmationDialog(
                "transactions.delete.confirm.title",
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("action.delete", role: .destructive) {
                    if let target = pendingDelete {
                        confirmDelete(target)
                    }
                    pendingDelete = nil
                }
                Button("action.cancel", role: .cancel) {
                    pendingDelete = nil
                }
            } message: {
                Text(
                    pendingDelete?.isTransfer == true
                        ? LocalizedStringKey("transactions.delete.transfer.message")
                        : LocalizedStringKey("transactions.delete.message")
                )
            }
            .alert(
                "error.title",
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
    }

    // MARK: - Subviews

    private var filterIcon: some View {
        ZStack(alignment: .topTrailing) {
            Image(
                systemName: viewModel.filter.hasAdvancedFilters
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease.circle"
            )

            if viewModel.filter.hasAdvancedFilters {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                    .offset(x: 2, y: -2)
                    .accessibilityHidden(true)
            }
        }
    }

    private func transactionList(groups: [TransactionDayGroup]) -> some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.items) { transaction in
                        Button {
                            editingTransaction = transaction
                        } label: {
                            TransactionRow(transaction: transaction)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            if !transaction.isTransfer {
                                Button {
                                    duplicate(transaction)
                                } label: {
                                    Label("transactions.action.duplicate", systemImage: "doc.on.doc.fill")
                                }
                                .tint(.blue)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                pendingDelete = transaction
                            } label: {
                                Label("action.delete", systemImage: "trash")
                            }
                            .tint(.red)

                            Button {
                                editingTransaction = transaction
                            } label: {
                                Label("action.edit", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                } header: {
                    daySectionHeader(group)
                }
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 80)
        }
    }

    private func daySectionHeader(_ group: TransactionDayGroup) -> some View {
        HStack {
            Text(
                group.day.formatted(
                    .dateTime.weekday(.abbreviated).day().month(.abbreviated).year()
                )
            )
            Spacer()
            Text(formatter.signedString(from: group.net))
                .monospacedDigit()
                .foregroundStyle(group.net > 0 ? Color.green : Color.secondary)
        }
        .textCase(nil)
        .font(.caption.weight(.semibold))
    }

    // MARK: - Actions

    private func duplicate(_ transaction: MoneyTransaction) {
        guard !transaction.isTransfer else { return }
        do {
            let copy = MoneyTransaction(
                amount: transaction.amount,
                type: transaction.type,
                date: Date(),
                note: transaction.note,
                account: transaction.account,
                category: transaction.category
            )
            context.insert(copy)
            try context.save()
            Haptics.success()
            Task {
                await environment.afterDataChange(context: context)
            }
        } catch {
            context.rollback()
            viewModel.errorMessage = ErrorMessage.text(for: error)
            Haptics.error()
        }
    }

    private func confirmDelete(_ transaction: MoneyTransaction) {
        if viewModel.delete(transaction, in: context) {
            Haptics.success()
            Task {
                await environment.afterDataChange(context: context)
            }
        } else {
            Haptics.error()
        }
    }
}

#Preview("Populated") {
    TransactionListView()
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

#Preview("Empty") {
    TransactionListView()
        .modelContainer(SampleData.makeEmptyContainer())
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

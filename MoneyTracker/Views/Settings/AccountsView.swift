import SwiftUI
import SwiftData

/// Lists active and archived accounts with live derived balances, archive toggling, editing, and safe deletion.
@MainActor
struct AccountsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context

    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var viewModel = CatalogViewModel()
    @State private var showCreateSheet = false
    @State private var editingAccount: Account?
    @State private var accountPendingDelete: Account?

    init() {}

    private var activeAccounts: [Account] {
        accounts.filter { !$0.isArchived }
    }

    private var archivedAccounts: [Account] {
        accounts.filter { $0.isArchived }
    }

    var body: some View {
        Group {
            if accounts.isEmpty {
                EmptyStateView(
                    symbol: "creditcard",
                    title: "accounts.empty.title",
                    message: "accounts.empty.message",
                    actionTitle: "accounts.action.add"
                ) {
                    showCreateSheet = true
                }
            } else {
                List {
                    if !activeAccounts.isEmpty {
                        Section("accounts.section.active") {
                            ForEach(activeAccounts) { account in
                                accountRow(account)
                            }
                        }
                    }

                    if !archivedAccounts.isEmpty {
                        Section {
                            ForEach(archivedAccounts) { account in
                                accountRow(account)
                            }
                        } header: {
                            Text("accounts.section.archived")
                        } footer: {
                            Text("accounts.section.archived.footnote")
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("settings.accounts")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showCreateSheet = true
                } label: {
                    Label("accounts.action.add", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            AccountFormView(existing: nil)
        }
        .sheet(item: $editingAccount) { account in
            AccountFormView(existing: account)
        }
        .confirmationDialog(
            "accounts.delete.confirm.title",
            isPresented: Binding(
                get: { accountPendingDelete != nil },
                set: { if !$0 { accountPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("action.delete", role: .destructive) {
                if let account = accountPendingDelete {
                    if viewModel.deleteAccount(account, in: context) {
                        Haptics.success()
                    } else {
                        Haptics.error()
                    }
                    accountPendingDelete = nil
                }
            }
            Button("action.cancel", role: .cancel) {
                accountPendingDelete = nil
            }
        } message: {
            Text("accounts.delete.confirm.message")
        }
        .alert(
            "accounts.error.title",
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

    private func canDelete(_ account: Account) -> Bool {
        (account.transactions ?? []).isEmpty && (account.recurringRules ?? []).isEmpty
    }

    private func accountRow(_ account: Account) -> some View {
        let balance = BalanceService.balance(of: account)
        let isHidden = environment.settings.areBalancesHidden
        let formattedBalance = Personalization.displayAmount(
            environment.formatter(for: account.currencyCode).string(from: balance),
            currencyCode: account.currencyCode,
            isHidden: isHidden
        )

        return Button {
            editingAccount = account
        } label: {
            HStack(spacing: 12) {
                Image(systemName: account.type.symbolName)
                    .font(.headline)
                    .foregroundStyle(account.isArchived ? Color.secondary : Color.accentColor)
                    .frame(width: 36, height: 36)
                    .background(
                        (account.isArchived ? Color.secondary : Color.accentColor).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(account.isArchived ? Color.secondary : Color.primary)

                    Text("\(account.type.displayName) • \(account.currencyCode)")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }

                Spacer()

                Text(formattedBalance)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(!isHidden && balance < 0 ? Color.red : (account.isArchived ? Color.secondary : Color.primary))
                    .privacySensitive()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canDelete(account) {
                Button(role: .destructive) {
                    accountPendingDelete = account
                } label: {
                    Label("action.delete", systemImage: "trash")
                }
            } else {
                Button {
                    _ = viewModel.deleteAccount(account, in: context)
                    Haptics.warning()
                } label: {
                    Label("action.delete", systemImage: "trash.slash")
                }
                .tint(.gray)
            }

            Button {
                viewModel.setArchived(account, !account.isArchived, in: context)
                Haptics.selection()
            } label: {
                Label(
                    account.isArchived
                        ? LocalizedStringKey("accounts.action.unarchive")
                        : LocalizedStringKey("accounts.action.archive"),
                    systemImage: account.isArchived ? "tray.and.arrow.up" : "archivebox"
                )
            }
            .tint(.orange)

            Button {
                editingAccount = account
            } label: {
                Label("action.edit", systemImage: "pencil")
            }
            .tint(.blue)
        }
    }
}

#Preview {
    NavigationStack {
        AccountsView()
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

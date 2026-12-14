import SwiftData
import SwiftUI

/// Sheet for creating an atomic account-to-account transfer.
@MainActor
struct TransferFormView: View {
    @Environment(AppEnvironment.self) private var environment

    @Query(
        filter: #Predicate<Account> { $0.isArchived == false },
        sort: \Account.createdAt
    )
    private var activeAccounts: [Account]

    init() {}

    var body: some View {
        TransferFormContent(
            accounts: activeAccounts,
            fallbackCurrency: environment.settings.currencyCode
        )
    }
}

@MainActor
private struct TransferFormContent: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let accounts: [Account]

    @State private var viewModel: TransferFormViewModel
    @State private var isSaving = false

    init(accounts: [Account], fallbackCurrency: String) {
        self.accounts = accounts
        self._viewModel = State(
            initialValue: TransferFormViewModel(
                accounts: accounts,
                fallbackCurrency: fallbackCurrency
            )
        )
    }

    var body: some View {
        @Bindable var vm = viewModel

        NavigationStack {
            Form {
                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.red)
                    }
                }

                if accounts.count < 2 {
                    Section {
                        Label("transfer.minimumAccounts.notice", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("transfer.section.accounts") {
                    Picker("transfer.source", selection: $vm.sourceAccount) {
                        if viewModel.sourceAccount == nil {
                            Text("form.selectAccount").tag(nil as Account?)
                        }
                        ForEach(accounts) { account in
                            Text(accountOptionTitle(account))
                                .tag(Optional(account))
                        }
                    }

                    Button {
                        Haptics.selection()
                        let previousSource = viewModel.sourceAccount
                        viewModel.sourceAccount = viewModel.destinationAccount
                        viewModel.destinationAccount = previousSource
                    } label: {
                        Label("transfer.swap", systemImage: "arrow.up.arrow.down")
                            .font(.subheadline.weight(.medium))
                    }
                    .disabled(accounts.count < 2)

                    Picker("transfer.destination", selection: $vm.destinationAccount) {
                        if viewModel.destinationAccount == nil {
                            Text("form.selectAccount").tag(nil as Account?)
                        }
                        ForEach(accounts) { account in
                            Text(accountOptionTitle(account))
                                .tag(Optional(account))
                        }
                    }

                    if let source = viewModel.sourceAccount,
                       let destination = viewModel.destinationAccount,
                       source.currencyCode != destination.currencyCode {
                        Label("transfer.error.currencyMismatch", systemImage: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                Section("transfer.section.amount") {
                    AmountField(
                        text: $vm.amountText,
                        currencyCode: viewModel.currencyCode
                    )
                }

                Section("transfer.section.details") {
                    DatePicker(
                        "transfer.date",
                        selection: $vm.date,
                        displayedComponents: [.date, .hourAndMinute]
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        TextField(
                            "transfer.note.placeholder",
                            text: $vm.note,
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                        .onChange(of: viewModel.note) { _, newValue in
                            if newValue.count > InputValidator.maxNoteLength {
                                viewModel.note = String(newValue.prefix(InputValidator.maxNoteLength))
                            }
                        }

                        Text("\(viewModel.note.count)/\(InputValidator.maxNoteLength)")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .accessibilityHidden(true)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("transfer.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        saveTransfer()
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                }
            }
            .onChange(of: accounts) { _, updated in
                if viewModel.sourceAccount == nil {
                    viewModel.sourceAccount = updated.first
                }
                if viewModel.destinationAccount == nil {
                    viewModel.destinationAccount = updated.dropFirst().first {
                        $0.currencyCode == viewModel.sourceAccount?.currencyCode
                    } ?? updated.dropFirst().first
                }
            }
        }
    }

    private func accountOptionTitle(_ account: Account) -> String {
        let balance = BalanceService.balance(of: account)
        let formatted = CurrencyFormatter(currencyCode: account.currencyCode).string(from: balance)
        return "\(account.name) (\(formatted))"
    }

    private func saveTransfer() {
        guard !isSaving else { return }
        if viewModel.save(in: context) {
            isSaving = true
            Haptics.success()
            Task {
                await environment.afterDataChange(context: context)
                dismiss()
            }
        } else {
            Haptics.error()
        }
    }
}

#Preview {
    TransferFormView()
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

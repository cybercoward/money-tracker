import SwiftUI
import SwiftData

/// Modal form to create or edit an account, supporting zero/negative opening balances and currency locking.
@MainActor
struct AccountFormView: View {
    let existing: Account?

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Account.createdAt) private var allAccounts: [Account]

    @State private var viewModel = CatalogViewModel()
    @State private var name = ""
    @State private var type: AccountType = .cash
    @State private var currencyCode = CurrencyCatalog.defaultCode
    @State private var openingBalanceText = ""
    @State private var isNegativeOpening = false
    @State private var didInitialize = false
    @State private var showDeleteConfirmation = false

    init(existing: Account?) {
        self.existing = existing
    }

    private let currencies = CurrencyCatalog.all()

    private var isCurrencyLocked: Bool {
        guard let existing else { return false }
        return !(existing.transactions ?? []).isEmpty
    }

    private var canDeleteExisting: Bool {
        guard let existing else { return false }
        return (existing.transactions ?? []).isEmpty && (existing.recurringRules ?? []).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }

                Section("accounts.form.section.details") {
                    TextField("accounts.form.name.placeholder", text: $name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()

                    Picker("accounts.form.type", selection: $type) {
                        ForEach(AccountType.allCases) { item in
                            Label(item.displayName, systemImage: item.symbolName)
                                .tag(item)
                        }
                    }
                }

                Section {
                    if isCurrencyLocked {
                        LabeledContent("accounts.form.currency") {
                            HStack(spacing: 6) {
                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(currencyCode)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Picker("accounts.form.currency", selection: $currencyCode) {
                            ForEach(currencies) { item in
                                Text("\(item.code) — \(item.name)")
                                    .tag(item.code)
                            }
                        }
                        .pickerStyle(.navigationLink)
                    }
                } header: {
                    Text("accounts.form.section.currency")
                } footer: {
                    if isCurrencyLocked {
                        Text("accounts.form.currency.locked.footnote")
                    }
                }

                Section {
                    AmountField(text: $openingBalanceText, currencyCode: currencyCode)

                    Toggle("accounts.form.opening.negative", isOn: $isNegativeOpening)
                        .onChange(of: isNegativeOpening) { _, _ in
                            Haptics.selection()
                        }
                } header: {
                    Text("accounts.form.section.opening")
                } footer: {
                    Text("accounts.form.opening.footnote")
                }

                if let existing {
                    Section {
                        Button {
                            viewModel.setArchived(existing, !existing.isArchived, in: context)
                            Haptics.selection()
                            dismiss()
                        } label: {
                            Label(
                                existing.isArchived
                                    ? LocalizedStringKey("accounts.action.unarchive")
                                    : LocalizedStringKey("accounts.action.archive"),
                                systemImage: existing.isArchived ? "tray.and.arrow.up" : "archivebox"
                            )
                        }

                        Button(role: .destructive) {
                            if canDeleteExisting {
                                showDeleteConfirmation = true
                            } else {
                                _ = viewModel.deleteAccount(existing, in: context)
                                Haptics.warning()
                            }
                        } label: {
                            Label("accounts.action.delete", systemImage: "trash")
                        }
                        .disabled(!canDeleteExisting)
                    } footer: {
                        if !canDeleteExisting {
                            Text("catalog.error.accountHasTransactions")
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(
                existing == nil
                    ? LocalizedStringKey("accounts.form.title.new")
                    : LocalizedStringKey("accounts.form.title.edit")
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
                        save()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                initializeIfNeeded()
            }
            .confirmationDialog(
                "accounts.delete.confirm.title",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("action.delete", role: .destructive) {
                    guard let existing else { return }
                    if viewModel.deleteAccount(existing, in: context) {
                        Haptics.success()
                        dismiss()
                    } else {
                        Haptics.error()
                    }
                }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("accounts.delete.confirm.message")
            }
        }
    }

    // MARK: - Helpers

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        if let existing {
            name = existing.name
            type = existing.type
            currencyCode = existing.currencyCode
            let formatter = CurrencyFormatter(currencyCode: existing.currencyCode)
            if existing.openingBalance < 0 {
                isNegativeOpening = true
                openingBalanceText = formatter.editableString(from: abs(existing.openingBalance))
            } else if existing.openingBalance > 0 {
                isNegativeOpening = false
                openingBalanceText = formatter.editableString(from: existing.openingBalance)
            } else {
                isNegativeOpening = false
                openingBalanceText = ""
            }
        } else {
            currencyCode = environment.settings.currencyCode
        }
    }

    private func save() {
        let raw = openingBalanceText.trimmingCharacters(in: .whitespaces)
        let hasMinusPrefix = raw.hasPrefix("-") || raw.hasPrefix("−")
        let unsigned = hasMinusPrefix
            ? String(raw.dropFirst()).trimmingCharacters(in: .whitespaces)
            : raw
        let effectiveNegative = isNegativeOpening || hasMinusPrefix
        let signedOpening = unsigned.isEmpty ? "" : (effectiveNegative ? "-\(unsigned)" : unsigned)

        if viewModel.saveAccount(
            existing: existing,
            name: name,
            type: type,
            openingBalanceText: signedOpening,
            currencyCode: currencyCode,
            allAccounts: allAccounts,
            in: context
        ) {
            Haptics.success()
            dismiss()
        } else {
            Haptics.error()
        }
    }
}

#Preview {
    AccountFormView(existing: nil)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

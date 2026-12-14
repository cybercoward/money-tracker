import SwiftUI
import SwiftData

/// Create or edit a recurring transaction rule, immediately generating any due occurrences after saving.
@MainActor
struct RecurringFormView: View {
    let existing: RecurringRule?

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Category.createdAt) private var categories: [Category]

    @State private var viewModel = RecurringViewModel()
    @State private var type: TransactionType = .expense
    @State private var amountText = ""
    @State private var frequency: Frequency = .monthly
    @State private var selectedAccountID: UUID?
    @State private var selectedCategoryID: UUID?
    @State private var startDate = Date()
    @State private var hasEndDate = false
    @State private var endDate = Date()
    @State private var note = ""
    @State private var isSaving = false
    @State private var didInitialize = false

    init(existing: RecurringRule?) {
        self.existing = existing
    }

    private var availableAccounts: [Account] {
        accounts.filter { !$0.isArchived || $0.id == existing?.account?.id }
    }

    private var filteredCategories: [Category] {
        categories.filter { $0.kind == type }
    }

    private var selectedAccount: Account? {
        availableAccounts.first { $0.id == selectedAccountID }
    }

    private var selectedCategory: Category? {
        filteredCategories.first { $0.id == selectedCategoryID }
    }

    private var activeCurrencyCode: String {
        selectedAccount?.currencyCode ?? environment.settings.currencyCode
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

                Section("recurring.form.section.amount") {
                    Picker("recurring.form.type", selection: $type) {
                        ForEach(TransactionType.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: type) { _, newType in
                        Haptics.selection()
                        if selectedCategory?.kind != newType {
                            selectedCategoryID = categories.first { $0.kind == newType }?.id
                        }
                    }

                    AmountField(text: $amountText, currencyCode: activeCurrencyCode)
                }

                Section("recurring.form.section.classification") {
                    Picker("recurring.form.account", selection: $selectedAccountID) {
                        Text("recurring.form.account.select")
                            .tag(UUID?.none)
                        ForEach(availableAccounts) { account in
                            Text("\(account.name) (\(account.currencyCode))")
                                .tag(Optional(account.id))
                        }
                    }

                    Picker("recurring.form.category", selection: $selectedCategoryID) {
                        Text("recurring.form.category.select")
                            .tag(UUID?.none)
                        ForEach(filteredCategories) { category in
                            Label(category.displayName, systemImage: category.symbolName)
                                .tag(Optional(category.id))
                        }
                    }
                }

                Section {
                    Picker("recurring.form.frequency", selection: $frequency) {
                        ForEach(Frequency.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }

                    DatePicker(
                        "recurring.form.startdate",
                        selection: $startDate,
                        displayedComponents: .date
                    )
                    .onChange(of: startDate) { _, newStart in
                        if endDate < newStart {
                            endDate = newStart
                        }
                    }

                    Toggle("recurring.form.hasenddate", isOn: $hasEndDate)
                        .onChange(of: hasEndDate) { _, enabled in
                            Haptics.selection()
                            if enabled && endDate < startDate {
                                endDate = Calendar.current.date(byAdding: .month, value: 6, to: startDate) ?? startDate
                            }
                        }

                    if hasEndDate {
                        DatePicker(
                            "recurring.form.enddate",
                            selection: $endDate,
                            in: startDate...,
                            displayedComponents: .date
                        )
                    }
                } header: {
                    Text("recurring.form.section.schedule")
                } footer: {
                    Text("recurring.form.schedule.footnote")
                }

                Section("recurring.form.section.note") {
                    TextField("recurring.form.note.placeholder", text: $note, axis: .vertical)
                        .lineLimit(1...3)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(
                existing == nil
                    ? LocalizedStringKey("recurring.form.title.new")
                    : LocalizedStringKey("recurring.form.title.edit")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                }
            }
            .onAppear {
                initializeIfNeeded()
            }
        }
    }

    // MARK: - Helpers

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        if let existing {
            type = existing.type
            frequency = existing.frequency
            selectedAccountID = existing.account?.id ?? availableAccounts.first?.id
            selectedCategoryID = existing.category?.id ?? categories.first { $0.kind == existing.type }?.id
            startDate = existing.startDate
            if let existingEnd = existing.endDate {
                hasEndDate = true
                endDate = existingEnd
            } else {
                hasEndDate = false
                endDate = Calendar.current.date(byAdding: .month, value: 6, to: existing.startDate) ?? existing.startDate
            }
            note = existing.note
            let currency = existing.account?.currencyCode ?? environment.settings.currencyCode
            amountText = CurrencyFormatter(currencyCode: currency).editableString(from: existing.amount)
        } else {
            selectedAccountID = availableAccounts.first?.id
            selectedCategoryID = categories.first { $0.kind == type }?.id
            endDate = Calendar.current.date(byAdding: .month, value: 6, to: startDate) ?? startDate
        }
    }

    private func save() {
        guard !isSaving else { return }
        if viewModel.save(
            existing: existing,
            amountText: amountText,
            type: type,
            frequency: frequency,
            startDate: startDate,
            endDate: hasEndDate ? endDate : nil,
            note: note,
            account: selectedAccount,
            category: selectedCategory,
            in: context
        ) {
            isSaving = true
            Haptics.success()
            Task {
                await environment.refresh(context: context)
                dismiss()
            }
        } else {
            Haptics.error()
        }
    }
}

#Preview {
    RecurringFormView(existing: nil)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

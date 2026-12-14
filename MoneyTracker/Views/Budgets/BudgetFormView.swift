import SwiftUI
import SwiftData

/// Create or edit a monthly spending limit for an expense category.
@MainActor
struct BudgetFormView: View {
    let existing: Budget?
    let year: Int
    let month: Int

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Category.createdAt) private var allCategories: [Category]
    @Query private var allBudgets: [Budget]

    @State private var viewModel = BudgetViewModel()
    @State private var selectedCategoryID: UUID?
    @State private var limitText = ""
    @State private var didInitialize = false
    @State private var isSaving = false

    init(existing: Budget?, year: Int, month: Int) {
        self.existing = existing
        self.year = year
        self.month = month
        _selectedCategoryID = State(initialValue: existing?.category?.id)
    }

    private var currencyCode: String {
        environment.settings.currencyCode
    }

    private var expenseCategories: [Category] {
        allCategories
            .filter { $0.kind == .expense }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    private var selectedCategory: Category? {
        expenseCategories.first { $0.id == selectedCategoryID }
    }

    private var monthLabel: String {
        DateRange.month(year: year, month: month).start
            .formatted(.dateTime.month(.wide).year())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("budgets.form.period") {
                        Text(monthLabel)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("budgets.form.category.section") {
                    if expenseCategories.isEmpty {
                        Text("budgets.form.category.empty")
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 12) {
                            if let selectedCategory {
                                CategoryIcon(
                                    symbolName: selectedCategory.symbolName,
                                    colorHex: selectedCategory.colorHex,
                                    size: 36
                                )
                            }
                            Picker("budgets.form.category", selection: $selectedCategoryID) {
                                Text("budgets.form.category.placeholder")
                                    .tag(UUID?.none)
                                ForEach(expenseCategories) { category in
                                    Label(category.displayName, systemImage: category.symbolName)
                                        .tag(Optional(category.id))
                                }
                            }
                        }
                    }
                }

                Section("budgets.form.limit.section") {
                    AmountField(text: $limitText, currencyCode: currencyCode)
                }

                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(
                existing == nil
                    ? LocalizedStringKey("budgets.form.title.new")
                    : LocalizedStringKey("budgets.form.title.edit")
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
                    .disabled(isSaving || expenseCategories.isEmpty)
                }
            }
            .onAppear(perform: initializeIfNeeded)
        }
    }

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        if let existing {
            selectedCategoryID = existing.category?.id
            limitText = CurrencyFormatter(currencyCode: currencyCode).editableString(from: existing.limit)
        } else if selectedCategoryID == nil {
            let budgetedIDs = Set(
                allBudgets
                    .filter { $0.year == year && $0.month == month }
                    .compactMap { $0.category?.id }
            )
            let defaultCategory = expenseCategories.first { !budgetedIDs.contains($0.id) }
                ?? expenseCategories.first
            selectedCategoryID = defaultCategory?.id
        }
    }

    private func save() {
        guard !isSaving else { return }
        let ok = viewModel.save(
            existing: existing,
            category: selectedCategory,
            limitText: limitText,
            year: year,
            month: month,
            currencyCode: currencyCode,
            allBudgets: allBudgets,
            in: context
        )
        if ok {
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

#Preview("New Budget") {
    let current = Calendar.current.yearAndMonth(of: Date())
    return BudgetFormView(existing: nil, year: current.year, month: current.month)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

#Preview("Edit Budget") {
    let budget = SampleData.sampleBudget
    return BudgetFormView(existing: budget, year: budget.year, month: budget.month)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

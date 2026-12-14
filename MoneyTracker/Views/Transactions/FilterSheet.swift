import SwiftData
import SwiftUI

/// Multi-criteria filter sheet for narrowing transactions by date, type, amount, accounts, and categories.
@MainActor
struct FilterSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Category.createdAt) private var categories: [Category]

    @Binding var filter: TransactionFilter
    let currencyCode: String

    @State private var minAmountText: String
    @State private var maxAmountText: String

    init(filter: Binding<TransactionFilter>, currencyCode: String) {
        self._filter = filter
        self.currencyCode = currencyCode.uppercased()
        let fmt = CurrencyFormatter(currencyCode: currencyCode)
        self._minAmountText = State(
            initialValue: filter.wrappedValue.minAmount.map { fmt.editableString(from: $0) } ?? ""
        )
        self._maxAmountText = State(
            initialValue: filter.wrappedValue.maxAmount.map { fmt.editableString(from: $0) } ?? ""
        )
    }

    private var formatter: CurrencyFormatter {
        CurrencyFormatter(currencyCode: currencyCode)
    }

    private var fractionDigits: Int {
        formatter.fractionDigits
    }

    private var decimalSeparator: String {
        formatter.locale.decimalSeparator ?? "."
    }

    private var visibleCategories: [Category] {
        guard let selectedType = filter.type else { return categories }
        return categories.filter { $0.kind == selectedType }
    }

    private var hasStartDateBinding: Binding<Bool> {
        Binding(
            get: { filter.startDate != nil },
            set: { enabled in
                filter.startDate = enabled ? (filter.startDate ?? Date()) : nil
            }
        )
    }

    private var startDateValueBinding: Binding<Date> {
        Binding(
            get: { filter.startDate ?? Date() },
            set: { filter.startDate = $0 }
        )
    }

    private var hasEndDateBinding: Binding<Bool> {
        Binding(
            get: { filter.endDate != nil },
            set: { enabled in
                filter.endDate = enabled ? (filter.endDate ?? Date()) : nil
            }
        )
    }

    private var endDateValueBinding: Binding<Date> {
        Binding(
            get: { filter.endDate ?? Date() },
            set: { filter.endDate = $0 }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("filter.section.type") {
                    Picker("filter.type", selection: $filter.type) {
                        Text("filter.type.all").tag(nil as TransactionType?)
                        ForEach(TransactionType.allCases) { item in
                            Text(item.displayName).tag(Optional(item))
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: filter.type) { _, newType in
                        Haptics.selection()
                        if let newType {
                            let allowedIDs = Set(
                                categories.filter { $0.kind == newType }.map(\.id)
                            )
                            filter.categoryIDs = filter.categoryIDs.intersection(allowedIDs)
                        }
                    }
                }

                Section("filter.section.dates") {
                    Toggle("filter.startDate.enable", isOn: hasStartDateBinding)
                    if filter.startDate != nil {
                        DatePicker(
                            "filter.startDate",
                            selection: startDateValueBinding,
                            displayedComponents: .date
                        )
                    }

                    Toggle("filter.endDate.enable", isOn: hasEndDateBinding)
                    if filter.endDate != nil {
                        DatePicker(
                            "filter.endDate",
                            selection: endDateValueBinding,
                            displayedComponents: .date
                        )
                    }
                }

                Section("filter.section.amount") {
                    HStack {
                        Text("filter.minAmount")
                        Spacer()
                        TextField(currencyCode, text: $minAmountText)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .keyboardType(fractionDigits == 0 ? .numberPad : .decimalPad)
                            .onChange(of: minAmountText) { _, newValue in
                                let clean = AmountField.sanitizeInput(
                                    newValue,
                                    fractionDigits: fractionDigits,
                                    decimalSeparator: decimalSeparator
                                )
                                if clean != newValue { minAmountText = clean }
                                filter.minAmount = clean.isEmpty ? nil : formatter.parse(clean)
                            }
                    }

                    HStack {
                        Text("filter.maxAmount")
                        Spacer()
                        TextField(currencyCode, text: $maxAmountText)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .keyboardType(fractionDigits == 0 ? .numberPad : .decimalPad)
                            .onChange(of: maxAmountText) { _, newValue in
                                let clean = AmountField.sanitizeInput(
                                    newValue,
                                    fractionDigits: fractionDigits,
                                    decimalSeparator: decimalSeparator
                                )
                                if clean != newValue { maxAmountText = clean }
                                filter.maxAmount = clean.isEmpty ? nil : formatter.parse(clean)
                            }
                    }
                }

                Section {
                    ForEach(accounts) { account in
                        let selected = filter.accountIDs.contains(account.id)
                        Button {
                            Haptics.selection()
                            toggleAccount(account.id)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: account.type.symbolName)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24)
                                    .accessibilityHidden(true)

                                Text(account.name)
                                    .foregroundStyle(.primary)

                                Text(account.currencyCode)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                Spacer()

                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.tint)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                } header: {
                    HStack {
                        Text("filter.section.accounts")
                        Spacer()
                        if !filter.accountIDs.isEmpty {
                            Button("filter.clearSection") {
                                Haptics.selection()
                                filter.accountIDs.removeAll()
                            }
                            .font(.caption)
                            .textCase(nil)
                        }
                    }
                }

                Section {
                    ForEach(visibleCategories) { category in
                        let selected = filter.categoryIDs.contains(category.id)
                        Button {
                            Haptics.selection()
                            toggleCategory(category.id)
                        } label: {
                            HStack(spacing: 12) {
                                CategoryIcon(
                                    symbolName: category.symbolName,
                                    colorHex: category.colorHex,
                                    size: 28
                                )

                                Text(category.displayName)
                                    .foregroundStyle(.primary)

                                Spacer()

                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.tint)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                } header: {
                    HStack {
                        Text("filter.section.categories")
                        Spacer()
                        if !filter.categoryIDs.isEmpty {
                            Button("filter.clearSection") {
                                Haptics.selection()
                                filter.categoryIDs.removeAll()
                            }
                            .font(.caption)
                            .textCase(nil)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("filter.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("filter.reset") {
                        Haptics.selection()
                        filter = TransactionFilter()
                        minAmountText = ""
                        maxAmountText = ""
                    }
                    .disabled(!filter.isActive && minAmountText.isEmpty && maxAmountText.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func toggleAccount(_ id: UUID) {
        if filter.accountIDs.contains(id) {
            filter.accountIDs.remove(id)
        } else {
            filter.accountIDs.insert(id)
        }
    }

    private func toggleCategory(_ id: UUID) {
        if filter.categoryIDs.contains(id) {
            filter.categoryIDs.remove(id)
        } else {
            filter.categoryIDs.insert(id)
        }
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State private var filter = TransactionFilter()

        var body: some View {
            FilterSheet(filter: $filter, currencyCode: SampleData.currencyCode)
        }
    }

    return PreviewWrapper()
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

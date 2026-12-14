import SwiftData
import SwiftUI

/// Form for creating or editing a transaction (and safely viewing/updating/deleting transfer legs).
@MainActor
struct TransactionFormView: View {
    @Environment(AppEnvironment.self) private var environment

    @Query(
        filter: #Predicate<Account> { $0.isArchived == false },
        sort: \Account.createdAt
    )
    private var activeAccounts: [Account]

    @Query(sort: \Category.createdAt)
    private var allCategories: [Category]

    private let mode: TransactionFormViewModel.Mode

    init(mode: TransactionFormViewModel.Mode) {
        self.mode = mode
    }

    var body: some View {
        TransactionFormContent(
            mode: mode,
            activeAccounts: activeAccounts,
            allCategories: allCategories,
            fallbackCurrency: environment.settings.currencyCode
        )
    }
}

@MainActor
private struct TransactionFormContent: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let activeAccounts: [Account]
    let allCategories: [Category]

    @State private var viewModel: TransactionFormViewModel
    @State private var showDeleteConfirmation = false
    @State private var isProcessing = false

    private let categoryColumns = [GridItem(.adaptive(minimum: 78), spacing: 12)]

    init(
        mode: TransactionFormViewModel.Mode,
        activeAccounts: [Account],
        allCategories: [Category],
        fallbackCurrency: String
    ) {
        self.activeAccounts = activeAccounts
        self.allCategories = allCategories
        self._viewModel = State(
            initialValue: TransactionFormViewModel(
                mode: mode,
                defaultAccount: activeAccounts.first,
                fallbackCurrency: fallbackCurrency
            )
        )
    }

    private var editingTransaction: MoneyTransaction? {
        if case .edit(let tx) = viewModel.mode {
            return tx
        }
        return nil
    }

    private var isTransferEdit: Bool {
        editingTransaction?.isTransfer == true
    }

    private var selectableAccounts: [Account] {
        var list = activeAccounts
        if let current = editingTransaction?.account,
           !list.contains(where: { $0.id == current.id }) {
            list.append(current)
        }
        return list
    }

    private var filteredCategories: [Category] {
        allCategories.filter { $0.kind == viewModel.type }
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

                if let tx = editingTransaction, tx.isTransfer {
                    transferSummarySection(tx)
                } else {
                    Section {
                        Picker("form.type", selection: $vm.type) {
                            ForEach(TransactionType.allCases) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: viewModel.type) { _, _ in
                            Haptics.selection()
                        }

                        AmountField(
                            text: $vm.amountText,
                            currencyCode: viewModel.currencyCode
                        )
                    }

                    Section("form.section.category") {
                        categoryGrid
                    }

                    Section("form.section.account") {
                        Picker("form.account", selection: $vm.account) {
                            if viewModel.account == nil {
                                Text("form.selectAccount").tag(nil as Account?)
                            }
                            ForEach(selectableAccounts) { account in
                                Text("\(account.name) (\(account.currencyCode))")
                                    .tag(Optional(account))
                            }
                        }
                    }
                }

                Section("form.section.details") {
                    DatePicker(
                        "form.date",
                        selection: $vm.date,
                        displayedComponents: [.date, .hourAndMinute]
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        TextField(
                            "form.note.placeholder",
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

                if viewModel.isEditing {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("form.delete", systemImage: "trash")
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .disabled(isProcessing)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(navigationTitleKey)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        handleSave()
                    }
                    .fontWeight(.semibold)
                    .disabled(isProcessing)
                }
            }
            .confirmationDialog(
                "transactions.delete.confirm.title",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("action.delete", role: .destructive) {
                    handleDelete()
                }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text(
                    isTransferEdit
                        ? LocalizedStringKey("transactions.delete.transfer.message")
                        : LocalizedStringKey("transactions.delete.message")
                )
            }
            .onChange(of: activeAccounts) { _, updated in
                if !viewModel.isEditing, viewModel.account == nil {
                    viewModel.account = updated.first
                }
            }
        }
    }

    private var navigationTitleKey: LocalizedStringKey {
        if isTransferEdit {
            return "transfer.title"
        }
        return viewModel.isEditing ? "form.title.edit" : "form.title.new"
    }

    // MARK: - Category Grid

    @ViewBuilder
    private var categoryGrid: some View {
        if filteredCategories.isEmpty {
            Text("form.categories.empty")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: categoryColumns, spacing: 12) {
                ForEach(filteredCategories) { category in
                    let isSelected = viewModel.category?.id == category.id
                    Button {
                        Haptics.selection()
                        viewModel.category = category
                    } label: {
                        VStack(spacing: 6) {
                            CategoryIcon(
                                symbolName: category.symbolName,
                                colorHex: category.colorHex,
                                size: 40
                            )
                            Text(category.displayName)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    isSelected
                                        ? Color(hex: category.colorHex).opacity(0.16)
                                        : Color.clear
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color(hex: category.colorHex) : Color.clear,
                                    lineWidth: 2
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(category.displayName))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Transfer Summary Section

    private func transferSummarySection(_ tx: MoneyTransaction) -> some View {
        let code = tx.account?.currencyCode ?? viewModel.currencyCode
        let signedText = CurrencyFormatter(currencyCode: code).signedString(from: tx.signedAmount)
        return Section("transfer.label") {
            HStack(spacing: 12) {
                CategoryIcon(
                    symbolName: "arrow.left.arrow.right.circle.fill",
                    colorHex: "#007AFF",
                    size: 40
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(tx.account?.name ?? "")
                        .font(.subheadline.weight(.semibold))
                    Text(signedText)
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.blue)
                }
            }
            .padding(.vertical, 4)

            Label("transfer.edit.notice", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Actions

    private func handleSave() {
        guard !isProcessing else { return }

        if let tx = editingTransaction, tx.isTransfer {
            saveTransferMetadata(tx)
            return
        }

        if viewModel.save(in: context) {
            isProcessing = true
            Haptics.success()
            Task {
                await environment.afterDataChange(context: context)
                dismiss()
            }
        } else {
            Haptics.error()
        }
    }

    private func saveTransferMetadata(_ tx: MoneyTransaction) {
        do {
            let cleanNote = try InputValidator.validateNote(viewModel.note)
            tx.note = cleanNote
            tx.date = viewModel.date
            if let pairID = tx.transferPairID {
                let siblings = try context.fetch(
                    FetchDescriptor<MoneyTransaction>(
                        predicate: #Predicate { $0.transferPairID == pairID }
                    )
                )
                for sibling in siblings {
                    sibling.date = viewModel.date
                }
            }
            try context.save()
            viewModel.errorMessage = nil
            isProcessing = true
            Haptics.success()
            Task {
                await environment.afterDataChange(context: context)
                dismiss()
            }
        } catch {
            context.rollback()
            viewModel.errorMessage = ErrorMessage.text(for: error)
            Haptics.error()
        }
    }

    private func handleDelete() {
        guard !isProcessing else { return }
        if viewModel.delete(in: context) {
            isProcessing = true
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

#Preview("Create") {
    TransactionFormView(mode: .create)
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

#Preview("Edit") {
    TransactionFormView(mode: .edit(SampleData.sampleTransaction))
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

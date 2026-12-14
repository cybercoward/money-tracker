import SwiftUI
import SwiftData

/// Create or edit a personal savings goal with custom icon, color, and optional deadline.
@MainActor
struct SavingsGoalFormView: View {
    let existing: SavingsGoal?

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = SavingsGoalViewModel()
    @State private var name = ""
    @State private var targetAmountText = ""
    @State private var savedAmountText = ""
    @State private var hasTargetDate = false
    @State private var targetDate = Calendar.current.date(byAdding: .month, value: 6, to: Date()) ?? Date()
    @State private var symbolName = Self.goalSymbols[0]
    @State private var colorHex = Self.colorPalette[0]
    @State private var note = ""
    @State private var didInitialize = false

    static let goalSymbols: [String] = [
        "shield.lefthalf.filled",
        "airplane",
        "house.fill",
        "car.fill",
        "laptopcomputer",
        "graduationcap.fill",
        "heart.fill",
        "sparkles",
        "gift.fill",
        "banknote.fill",
        "star.fill",
        "bag.fill",
        "cart.fill",
        "iphone",
        "camera.fill",
        "gamecontroller.fill",
        "bicycle",
        "cross.case.fill",
        "book.fill",
        "chart.line.uptrend.xyaxis",
        "building.columns.fill",
        "leaf.fill",
        "pawprint.fill",
        "crown.fill"
    ]

    static let colorPalette: [String] = [
        "#34C759",
        "#007AFF",
        "#FF9500",
        "#FF2D55",
        "#AF52DE",
        "#5856D6",
        "#FF3B30",
        "#00C7BE",
        "#30B0C7",
        "#32ADE6",
        "#FFCC00",
        "#A2845E"
    ]

    private let symbolColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 6)
    private let colorColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 6)

    init(existing: SavingsGoal? = nil) {
        self.existing = existing
    }

    private var currencyCode: String {
        existing?.currencyCode ?? environment.settings.currencyCode
    }

    var body: some View {
        NavigationStack {
            Form {
                previewSection
                detailsSection
                amountsSection
                deadlineSection
                appearanceSection
                noteSection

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
                    ? LocalizedStringKey("goals.form.title.new")
                    : LocalizedStringKey("goals.form.title.edit")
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
            .onAppear(perform: initializeIfNeeded)
        }
    }

    private var previewSection: some View {
        Section {
            HStack(spacing: 14) {
                CategoryIcon(symbolName: symbolName, colorHex: colorHex, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("goals.form.preview.placeholder")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(name)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    Text(currencyCode)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)
        }
    }

    private var detailsSection: some View {
        Section("goals.form.name.section") {
            TextField("goals.form.name.placeholder", text: $name)
                .textInputAutocapitalization(.words)
        }
    }

    private var amountsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("goals.form.target.label")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                AmountField(text: $targetAmountText, currencyCode: currencyCode)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("goals.form.saved.label")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                AmountField(text: $savedAmountText, currencyCode: currencyCode)
            }
        } header: {
            Text("goals.form.amounts.section")
        }
    }

    private var deadlineSection: some View {
        Section("goals.form.deadline.section") {
            Toggle("goals.form.deadline.toggle", isOn: $hasTargetDate.animation(.snappy))
            if hasTargetDate {
                DatePicker(
                    "goals.form.deadline.picker",
                    selection: $targetDate,
                    displayedComponents: .date
                )
            }
        }
    }

    private var appearanceSection: some View {
        Section("goals.form.appearance.section") {
            VStack(alignment: .leading, spacing: 10) {
                Text("goals.form.color.label")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: colorColumns, spacing: 12) {
                    ForEach(Self.colorPalette, id: \.self) { hex in
                        let isSelected = colorHex.caseInsensitiveCompare(hex) == .orderedSame
                        Button {
                            colorHex = hex
                            Haptics.selection()
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 34, height: 34)
                                .overlay {
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                                .overlay {
                                    Circle()
                                        .strokeBorder(
                                            isSelected ? Color.primary : Color.clear,
                                            lineWidth: 2
                                        )
                                        .padding(-3)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(hex))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("goals.form.icon.label")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: symbolColumns, spacing: 12) {
                    ForEach(Self.goalSymbols, id: \.self) { symbol in
                        let isSelected = symbolName == symbol
                        Button {
                            symbolName = symbol
                            Haptics.selection()
                        } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .frame(width: 40, height: 40)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isSelected ? Color(hex: colorHex) : Color(.secondarySystemFill))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(symbol))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var noteSection: some View {
        Section("goals.form.note.section") {
            TextField("goals.form.note.placeholder", text: $note, axis: .vertical)
                .lineLimit(2...4)
        }
    }

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        guard let existing else { return }
        let formatter = CurrencyFormatter(currencyCode: existing.currencyCode)
        name = existing.name
        targetAmountText = formatter.editableString(from: existing.targetAmount)
        savedAmountText = existing.savedAmount > 0 ? formatter.editableString(from: existing.savedAmount) : ""
        if let existingDate = existing.targetDate {
            hasTargetDate = true
            targetDate = existingDate
        } else {
            hasTargetDate = false
        }
        symbolName = existing.symbolName
        colorHex = existing.colorHex
        note = existing.note
    }

    private func save() {
        let ok = viewModel.save(
            existing: existing,
            name: name,
            targetAmountText: targetAmountText,
            savedAmountText: savedAmountText,
            currencyCode: currencyCode,
            targetDate: hasTargetDate ? targetDate : nil,
            symbolName: symbolName,
            colorHex: colorHex,
            note: note,
            in: context
        )
        if ok {
            Haptics.success()
            dismiss()
        } else {
            Haptics.error()
        }
    }
}

#Preview("New Savings Goal") {
    SavingsGoalFormView(existing: nil)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

#Preview("Edit Savings Goal") {
    SavingsGoalFormView(existing: SampleData.savingsGoals.first)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

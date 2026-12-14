import SwiftUI
import SwiftData
import UIKit

/// Create or edit a category with a live icon preview, 16-color palette, and 48 validated SF Symbols.
@MainActor
struct CategoryFormView: View {
    let existing: Category?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Category.createdAt) private var allCategories: [Category]

    @State private var viewModel = CatalogViewModel()
    @State private var name = ""
    @State private var kind: TransactionType = .expense
    @State private var symbolName = "tag.fill"
    @State private var colorHex = "#007AFF"
    @State private var didInitialize = false

    init(existing: Category?) {
        self.existing = existing
    }

    private static let colorPalette: [String] = [
        "#FF3B30", "#FF2D55", "#FF6B35", "#FF9500",
        "#FFCC00", "#34C759", "#00C7BE", "#30B0C7",
        "#32ADE6", "#64D2FF", "#007AFF", "#5856D6",
        "#AF52DE", "#BF5AF2", "#A2845E", "#8E8E93"
    ]

    private static let candidateSymbols: [String] = [
        // Dining & Groceries
        "fork.knife", "cup.and.saucer.fill", "cart.fill", "takeoutbag.and.cup.and.straw.fill",
        // Transport & Travel
        "car.fill", "bus.fill", "tram.fill", "airplane", "fuelpump.fill", "bicycle",
        // Home & Utilities
        "house.fill", "bolt.fill", "drop.fill", "wifi", "flame.fill", "doc.text.fill",
        // Shopping & Lifestyle
        "bag.fill", "tshirt.fill", "tag.fill", "shippingbox.fill",
        // Health & Fitness
        "cross.case.fill", "heart.fill", "pills.fill", "stethoscope", "figure.run", "dumbbell.fill",
        // Entertainment & Hobbies
        "gamecontroller.fill", "tv.fill", "film.fill", "music.note", "ticket.fill", "camera.fill",
        // Education & Work
        "book.fill", "graduationcap.fill", "newspaper.fill", "pencil.and.ruler.fill",
        "briefcase.fill", "laptopcomputer",
        // Finance & Income
        "banknote.fill", "creditcard.fill", "building.columns.fill", "chart.line.uptrend.xyaxis",
        "percent", "iphone.gen3",
        // Family, Gifts & General
        "gift.fill", "pawprint.fill", "sparkles", "ellipsis.circle.fill"
    ]

    private var validatedSymbols: [String] {
        var list = Self.candidateSymbols.filter { UIImage(systemName: $0) != nil }
        if !list.contains(symbolName), UIImage(systemName: symbolName) != nil {
            list.insert(symbolName, at: 0)
        }
        return list
    }

    private let colorColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 8)
    private let symbolColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

    private var isDefaultCategory: Bool {
        existing?.isDefault == true
    }

    private var previewTitle: String {
        if let existing, existing.isDefault {
            return existing.displayName
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "categories.form.preview.placeholder") : trimmed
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

                previewSection
                detailsSection
                colorPaletteSection
                symbolGridSection
            }
            .navigationTitle(
                existing == nil
                    ? LocalizedStringKey("categories.form.title.new")
                    : LocalizedStringKey("categories.form.title.edit")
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
        }
    }

    // MARK: - Sections

    private var previewSection: some View {
        Section {
            VStack(spacing: 10) {
                CategoryIcon(symbolName: symbolName, colorHex: colorHex, size: 56)
                Text(previewTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(kind.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    private var detailsSection: some View {
        Section {
            if let existing, existing.isDefault {
                LabeledContent("categories.form.name", value: existing.displayName)
            } else {
                TextField("categories.form.name.placeholder", text: $name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
            }

            if existing == nil {
                Picker("categories.form.kind", selection: $kind) {
                    ForEach(TransactionType.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: kind) { _, _ in
                    Haptics.selection()
                }
            } else {
                LabeledContent("categories.form.kind", value: kind.displayName)
            }
        } header: {
            Text("categories.form.section.details")
        } footer: {
            if isDefaultCategory {
                Text("categories.form.default.readonly.footnote")
            }
        }
    }

    private var colorPaletteSection: some View {
        Section("categories.form.section.color") {
            LazyVGrid(columns: colorColumns, spacing: 12) {
                ForEach(Self.colorPalette, id: \.self) { hex in
                    let isSelected = colorHex.caseInsensitiveCompare(hex) == .orderedSame
                    Button {
                        colorHex = hex
                        Haptics.selection()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 32, height: 32)

                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(3)
                        .overlay {
                            if isSelected {
                                Circle()
                                    .strokeBorder(Color(hex: hex), lineWidth: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(hex))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
    }

    private var symbolGridSection: some View {
        Section("categories.form.section.icon") {
            LazyVGrid(columns: symbolColumns, spacing: 12) {
                ForEach(validatedSymbols, id: \.self) { symbol in
                    let isSelected = symbolName == symbol
                    Button {
                        symbolName = symbol
                        Haptics.selection()
                    } label: {
                        Image(systemName: symbol)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .frame(width: 42, height: 42)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isSelected ? Color(hex: colorHex) : Color(.secondarySystemGroupedBackground))
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color(hex: colorHex) : Color.secondary.opacity(0.2),
                                        lineWidth: 1
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(symbol))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Helpers

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        guard let existing else { return }
        name = existing.displayName
        kind = existing.kind
        symbolName = existing.symbolName
        colorHex = existing.colorHex
    }

    private func save() {
        let submittedName = isDefaultCategory ? (existing?.displayName ?? name) : name
        if viewModel.saveCategory(
            existing: existing,
            name: submittedName,
            symbolName: symbolName,
            colorHex: colorHex,
            kind: kind,
            allCategories: allCategories,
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
    CategoryFormView(existing: nil)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

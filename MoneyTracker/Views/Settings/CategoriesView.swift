import SwiftUI
import SwiftData

/// Displays Expense and Income categories with icons, Default badges, editing, and safe custom deletion.
@MainActor
struct CategoriesView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: \Category.createdAt) private var categories: [Category]

    @State private var viewModel = CatalogViewModel()
    @State private var showCreateSheet = false
    @State private var editingCategory: Category?
    @State private var categoryPendingDelete: Category?

    init() {}

    private var expenseCategories: [Category] {
        categories.filter { $0.kind == .expense }
    }

    private var incomeCategories: [Category] {
        categories.filter { $0.kind == .income }
    }

    var body: some View {
        Group {
            if categories.isEmpty {
                EmptyStateView(
                    symbol: "square.grid.2x2",
                    title: "categories.empty.title",
                    message: "categories.empty.message",
                    actionTitle: "categories.action.add"
                ) {
                    showCreateSheet = true
                }
            } else {
                List {
                    Section("categories.section.expense") {
                        ForEach(expenseCategories) { category in
                            categoryRow(category)
                        }
                    }

                    Section("categories.section.income") {
                        ForEach(incomeCategories) { category in
                            categoryRow(category)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("settings.categories")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showCreateSheet = true
                } label: {
                    Label("categories.action.add", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            CategoryFormView(existing: nil)
        }
        .sheet(item: $editingCategory) { category in
            CategoryFormView(existing: category)
        }
        .confirmationDialog(
            "categories.delete.confirm.title",
            isPresented: Binding(
                get: { categoryPendingDelete != nil },
                set: { if !$0 { categoryPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("action.delete", role: .destructive) {
                if let category = categoryPendingDelete {
                    if viewModel.deleteCategory(category, allCategories: categories, in: context) {
                        Haptics.success()
                    } else {
                        Haptics.error()
                    }
                    categoryPendingDelete = nil
                }
            }
            Button("action.cancel", role: .cancel) {
                categoryPendingDelete = nil
            }
        } message: {
            Text("categories.delete.confirm.message")
        }
        .alert(
            "categories.error.title",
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

    private func categoryRow(_ category: Category) -> some View {
        Button {
            editingCategory = category
        } label: {
            HStack(spacing: 12) {
                CategoryIcon(
                    symbolName: category.symbolName,
                    colorHex: category.colorHex,
                    size: 36
                )

                Text(category.displayName)
                    .font(.body)
                    .foregroundStyle(.primary)

                Spacer()

                if category.isDefault {
                    Text("categories.badge.default")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !category.isDefault {
                Button(role: .destructive) {
                    categoryPendingDelete = category
                } label: {
                    Label("action.delete", systemImage: "trash")
                }
            }

            Button {
                editingCategory = category
            } label: {
                Label("action.edit", systemImage: "pencil")
            }
            .tint(.blue)
        }
    }
}

#Preview {
    NavigationStack {
        CategoriesView()
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

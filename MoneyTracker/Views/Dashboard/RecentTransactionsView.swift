import SwiftUI
import SwiftData

/// Reusable transaction row displaying regular income/expense items as well as paired account transfers.
@MainActor
struct TransactionRow: View {
    @Environment(AppEnvironment.self) private var environment

    let transaction: MoneyTransaction

    init(transaction: MoneyTransaction) {
        self.transaction = transaction
    }

    private var currencyCode: String {
        transaction.account?.currencyCode ?? environment.settings.currencyCode
    }

    private var formattedSignedAmount: String {
        CurrencyFormatter(currencyCode: currencyCode).signedString(from: transaction.signedAmount)
    }

    private var amountColor: Color {
        if transaction.isTransfer {
            return .blue
        }
        return transaction.type == .income ? .green : .red
    }

    var body: some View {
        HStack(spacing: 12) {
            icon

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    titleText
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if transaction.recurringRuleID != nil {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(Text("transactions.recurring.badge"))
                    }
                }

                subtitleView
            }

            Spacer(minLength: 8)

            Text(formattedSignedAmount)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(amountColor)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        if transaction.isTransfer {
            CategoryIcon(
                symbolName: "arrow.left.arrow.right.circle.fill",
                colorHex: "#007AFF",
                size: 38
            )
        } else {
            CategoryIcon(
                symbolName: transaction.category?.symbolName ?? "questionmark.circle.fill",
                colorHex: transaction.category?.colorHex ?? "#8E8E93",
                size: 38
            )
        }
    }

    @ViewBuilder
    private var titleText: some View {
        if transaction.isTransfer {
            Text("transfer.label")
        } else if let category = transaction.category {
            Text(category.displayName)
        } else {
            Text("category.uncategorized")
        }
    }

    @ViewBuilder
    private var subtitleView: some View {
        let accountName = transaction.account?.name ?? ""
        let cleanNote = transaction.note.trimmingCharacters(in: .whitespacesAndNewlines)

        if !accountName.isEmpty && !cleanNote.isEmpty {
            Text("\(accountName) • \(cleanNote)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else if !accountName.isEmpty {
            Text(accountName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else if !cleanNote.isEmpty {
            Text(cleanNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// Recent transactions card displayed on the Dashboard.
@MainActor
struct RecentTransactionsView: View {
    let transactions: [MoneyTransaction]

    init(transactions: [MoneyTransaction]) {
        self.transactions = transactions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("dashboard.recent.title")
                .font(.headline)

            if transactions.isEmpty {
                EmptyStateView(
                    symbol: "tray",
                    title: "dashboard.recent.empty.title",
                    message: "dashboard.recent.empty.message"
                )
                .frame(minHeight: 160)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(transactions.enumerated()), id: \.element.id) { index, transaction in
                        TransactionRow(transaction: transaction)
                            .padding(.vertical, 6)

                        if index < transactions.count - 1 {
                            Divider()
                                .padding(.leading, 50)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }
}

#Preview {
    RecentTransactionsView(transactions: Array(SampleData.transactions.prefix(5)))
        .padding()
        .background(Color(.systemGroupedBackground))
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

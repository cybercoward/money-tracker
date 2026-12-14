import SwiftUI
import SwiftData

/// Standard empty-state placeholder built on `ContentUnavailableView`.
struct EmptyStateView: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let actionTitle: LocalizedStringKey?
    let action: (() -> Void)?

    init(
        symbol: String,
        title: LocalizedStringKey,
        message: LocalizedStringKey,
        actionTitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil
    ) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

#Preview {
    EmptyStateView(
        symbol: "tray",
        title: "transactions.empty.title",
        message: "transactions.empty.message",
        actionTitle: "transactions.resetFilters",
        action: {}
    )
    .modelContainer(SampleData.container)
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

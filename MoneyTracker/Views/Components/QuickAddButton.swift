import SwiftUI
import SwiftData

/// Floating circular action button for quickly adding a transaction.
@MainActor
struct QuickAddButton: View {
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.accentColor))
                .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)
        }
        .contentShape(Circle())
        .accessibilityLabel(Text("quickadd.label"))
        .accessibilityHint(Text("quickadd.hint"))
    }
}

#Preview {
    QuickAddButton {}
        .padding()
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

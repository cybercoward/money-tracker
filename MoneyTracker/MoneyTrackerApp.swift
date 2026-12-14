import SwiftUI
import SwiftData

@main
@MainActor
struct MoneyTrackerApp: App {
    @State private var environment: AppEnvironment
    private let container: Result<ModelContainer, Error>

    init() {
        let env = AppEnvironment()
        _environment = State(initialValue: env)
        // CloudKit stays off unless the user enabled the optional iCloud module.
        container = Result {
            try PersistenceController.makeContainer(
                cloudKit: CloudSyncConfiguration.database(enabled: env.settings.isCloudSyncEnabled)
            )
        }
    }

    var body: some Scene {
        WindowGroup {
            switch container {
            case .success(let container):
                RootView()
                    .environment(environment)
                    .modelContainer(container)
            case .failure(let error):
                StartupErrorView(errorType: String(describing: type(of: error)))
            }
        }
    }
}

/// Shown when the database cannot be opened. Never reveals error details or crashes.
struct StartupErrorView: View {
    let errorType: String

    var body: some View {
        ContentUnavailableView {
            Label("startup.error.title", systemImage: "exclamationmark.triangle.fill")
        } description: {
            Text("startup.error.message")
        }
        .onAppear {
            AppLogger.persistence.fault("Container failed to open: \(errorType, privacy: .public)")
        }
    }
}

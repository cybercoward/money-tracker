import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case dashboard, transactions, budgets, reports, settings
}

/// Lock gate + tab shell + quick-add button.
///
/// Security decisions:
/// - While locked the tab content is NOT in the view hierarchy at all (not merely covered),
///   so it cannot be read by VoiceOver, screenshots of the hierarchy, or leaked through a
///   sheet that stayed open. Sheets inside removed views are dismissed automatically.
/// - `privacyBlur()` blurs everything whenever the scene is not active (app switcher
///   snapshot, Control Center, incoming call).
@MainActor
struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    @State private var selection: AppTab = .dashboard
    @State private var showQuickAdd = false
    @State private var showOnboarding = false

    private var onboardingSheetBinding: Binding<Bool> {
        Binding(
            get: { !environment.auth.isLocked && showOnboarding },
            set: { isPresented in
                showOnboarding = isPresented
                if !isPresented && !environment.auth.isLocked {
                    environment.settings.hasCompletedOnboarding = true
                }
            }
        )
    }

    var body: some View {
        ZStack {
            if environment.auth.isLocked {
                LockView()
                    .transition(.opacity)
            } else {
                tabs
                    .transition(.opacity)
            }
        }
        .tint(environment.settings.appTheme.color)
        .animation(.easeInOut(duration: 0.2), value: environment.auth.isLocked)
        .privacyBlur(blockScreenCapture: environment.settings.blockScreenCapture)
        .onChange(of: environment.auth.isLocked) { _, locked in
            if locked {
                showQuickAdd = false
                SecureExportService.cleanUp()
            } else if !environment.settings.hasCompletedOnboarding {
                showOnboarding = true
            }
        }
        .onChange(of: scenePhase) { _, phase in
            environment.auth.scenePhaseChanged(to: phase)
            switch phase {
            case .active:
                Task { await environment.refreshOnActivation(context: context) }
            case .background:
                SecureExportService.cleanUp()
            default:
                break
            }
        }
        .task {
            environment.bootstrap(context: context)
            showOnboarding = !environment.settings.hasCompletedOnboarding
            await environment.refreshOnActivation(context: context)
        }
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            DashboardView()
                .tabItem { Label("tab.dashboard", systemImage: "chart.pie.fill") }
                .tag(AppTab.dashboard)
            TransactionListView()
                .tabItem { Label("tab.transactions", systemImage: "list.bullet.rectangle.fill") }
                .tag(AppTab.transactions)
            BudgetListView()
                .tabItem { Label("tab.budgets", systemImage: "target") }
                .tag(AppTab.budgets)
            ReportsView()
                .tabItem { Label("tab.reports", systemImage: "chart.bar.xaxis") }
                .tag(AppTab.reports)
            SettingsView()
                .tabItem { Label("tab.settings", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .overlay(alignment: .bottomTrailing) {
            if selection != .settings {
                QuickAddButton { showQuickAdd = true }
                    .padding(.trailing, 20)
                    .padding(.bottom, 64)
            }
        }
        .sheet(isPresented: $showQuickAdd) {
            TransactionFormView(mode: .create)
                .tint(environment.settings.appTheme.color)
        }
        .sheet(isPresented: onboardingSheetBinding, onDismiss: {
            if !environment.auth.isLocked {
                environment.settings.hasCompletedOnboarding = true
            }
        }) {
            OnboardingView()
        }
    }
}

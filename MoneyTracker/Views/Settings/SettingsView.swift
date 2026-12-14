import SwiftUI
import SwiftData

/// Main Settings hub organized into Financial Setup, Security & Privacy, Data & Backup, and About.
@MainActor
struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context

    @State private var showNotificationDeniedAlert = false

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private var budgetNotificationsBinding: Binding<Bool> {
        Binding(
            get: { environment.settings.areBudgetNotificationsEnabled },
            set: { enabled in
                if enabled {
                    environment.settings.areBudgetNotificationsEnabled = true
                    Task {
                        let granted = await environment.notifications.requestAuthorization()
                        if granted {
                            Haptics.selection()
                            await environment.afterDataChange(context: context)
                        } else {
                            environment.settings.areBudgetNotificationsEnabled = false
                            Haptics.warning()
                            showNotificationDeniedAlert = true
                        }
                    }
                } else {
                    environment.settings.areBudgetNotificationsEnabled = false
                    environment.notifications.removeAll()
                    Haptics.selection()
                }
            }
        )
    }

    var body: some View {
        @Bindable var settings = environment.settings

        NavigationStack {
            List {
                profileSection
                financialSetupSection
                securityAndPrivacySection(settings: settings)
                dataAndBackupSection
                aboutAndPrivacySection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("settings.title")
            .alert("settings.notifications.denied.title", isPresented: $showNotificationDeniedAlert) {
                Button("action.ok", role: .cancel) {}
            } message: {
                Text("settings.notifications.denied.message")
            }
        }
    }

    // MARK: - Sections

    private var profileSection: some View {
        let trimmedName = InputValidator.sanitize(environment.settings.ownerName)
        let theme = environment.settings.appTheme

        return Section("settings.section.profile") {
            NavigationLink {
                PersonalizationView()
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(theme.color)
                            .frame(width: 48, height: 48)

                        Text(Personalization.initials(for: environment.settings.ownerName))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        if trimmedName.isEmpty {
                            Text("personalization.profile.defaultTitle")
                                .font(.headline)
                                .foregroundStyle(Color.primary)
                        } else {
                            Text(trimmedName)
                                .font(.headline)
                                .foregroundStyle(Color.primary)
                        }

                        HStack(spacing: 6) {
                            Circle()
                                .fill(theme.color)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)

                            Text(theme.displayName)
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var financialSetupSection: some View {
        Section("settings.section.financial") {
            NavigationLink {
                AccountsView()
            } label: {
                Label("settings.accounts", systemImage: "creditcard.fill")
            }

            NavigationLink {
                CategoriesView()
            } label: {
                Label("settings.categories", systemImage: "square.grid.2x2.fill")
            }

            NavigationLink {
                RecurringView()
            } label: {
                Label("settings.recurring", systemImage: "repeat")
            }

            NavigationLink {
                CurrencyPickerView()
            } label: {
                HStack {
                    Label("settings.currency", systemImage: "banknote.fill")
                    Spacer()
                    Text(environment.settings.currencyCode)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }

    private func securityAndPrivacySection(settings: SettingsStore) -> some View {
        @Bindable var bindableSettings = settings

        return Section {
            NavigationLink {
                SecuritySettingsView()
            } label: {
                HStack {
                    Label("settings.security", systemImage: "lock.shield.fill")
                    Spacer()
                    Text(
                        environment.settings.isLockEnabled && environment.settings.hasPasscode
                            ? LocalizedStringKey("settings.security.status.on")
                            : LocalizedStringKey("settings.security.status.off")
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: budgetNotificationsBinding) {
                Label("settings.notifications.enabled", systemImage: "bell.badge.fill")
            }

            Toggle(isOn: $bindableSettings.notificationsShowCategory) {
                Label("settings.notifications.showcategory", systemImage: "eye.slash.fill")
            }
            .disabled(!environment.settings.areBudgetNotificationsEnabled)
            .onChange(of: environment.settings.notificationsShowCategory) { _, _ in
                Haptics.selection()
            }
        } header: {
            Text("settings.section.security")
        } footer: {
            Text("settings.notifications.privacy.footnote")
        }
    }

    private var dataAndBackupSection: some View {
        Section("settings.section.data") {
            NavigationLink {
                ImportExportView()
            } label: {
                Label("settings.importexport", systemImage: "arrow.up.arrow.down.circle.fill")
            }

            NavigationLink {
                CloudSyncSettingsView()
            } label: {
                HStack {
                    Label("settings.icloud", systemImage: "icloud.fill")
                    Spacer()
                    Text(
                        environment.settings.isCloudSyncEnabled
                            ? LocalizedStringKey("settings.icloud.status.on")
                            : LocalizedStringKey("settings.icloud.status.off")
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var aboutAndPrivacySection: some View {
        Section("settings.section.about") {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("settings.about.offline.title")
                            .font(.subheadline.weight(.semibold))
                        Text("settings.about.offline.badge")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.15), in: Capsule())
                            .foregroundStyle(.green)
                    }
                    Text("settings.about.offline.message")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("settings.about.telemetry.title")
                        .font(.subheadline.weight(.semibold))
                    Text("settings.about.telemetry.message")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            LabeledContent("settings.about.version", value: appVersionText)
        }
    }
}

#Preview {
    SettingsView()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

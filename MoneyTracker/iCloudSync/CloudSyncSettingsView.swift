import SwiftUI
import SwiftData

/// Settings screen for the OPTIONAL private-iCloud sync module, off by default for strict offline privacy.
@MainActor
struct CloudSyncSettingsView: View {
    @Environment(AppEnvironment.self) private var environment

    @State private var showEnableConfirmation = false
    @State private var hasPendingRelaunchChange = false

    private var isSignedInToICloud: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    private var syncToggleBinding: Binding<Bool> {
        Binding(
            get: { environment.settings.isCloudSyncEnabled },
            set: { newValue in
                if newValue {
                    showEnableConfirmation = true
                } else {
                    environment.settings.isCloudSyncEnabled = false
                    hasPendingRelaunchChange = true
                    Haptics.selection()
                }
            }
        )
    }

    var body: some View {
        List {
            optionalModuleBannerSection
            accountStatusAndToggleSection
            privacyTradeOffSection

            if hasPendingRelaunchChange {
                relaunchNoticeSection
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("settings.icloud")
        .confirmationDialog(
            "icloud.confirm.title",
            isPresented: $showEnableConfirmation,
            titleVisibility: .visible
        ) {
            Button("icloud.confirm.enable") {
                environment.settings.isCloudSyncEnabled = true
                hasPendingRelaunchChange = true
                Haptics.success()
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("icloud.confirm.message")
        }
    }

    // MARK: - Sections

    private var optionalModuleBannerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "icloud.and.arrow.up.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)

                    Text("icloud.banner.badge")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(.tint)
                }

                Text("icloud.banner.title")
                    .font(.headline)

                Text("icloud.banner.description")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
    }

    private var accountStatusAndToggleSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(
                    systemName: isSignedInToICloud
                        ? "person.crop.circle.badge.checkmark"
                        : "person.crop.circle.badge.exclamationmark"
                )
                .font(.title3)
                .foregroundStyle(isSignedInToICloud ? Color.green : Color.orange)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("icloud.account.label")
                        .font(.subheadline.weight(.medium))
                    Text(
                        isSignedInToICloud
                            ? LocalizedStringKey("icloud.account.signedin")
                            : LocalizedStringKey("icloud.account.signedout")
                    )
                    .font(.caption)
                    .foregroundStyle(isSignedInToICloud ? Color.secondary : Color.orange)
                }
            }
            .padding(.vertical, 2)

            Toggle(isOn: syncToggleBinding) {
                Label("icloud.toggle.enable", systemImage: "arrow.triangle.2.circlepath.icloud")
            }

            LabeledContent("icloud.container.label", value: CloudSyncConfiguration.containerIdentifier)
                .font(.caption)
        } header: {
            Text("icloud.section.status")
        } footer: {
            Text("icloud.relaunch.footnote")
        }
    }

    private var privacyTradeOffSection: some View {
        Section("icloud.section.privacy") {
            privacyRow(
                symbol: "network",
                color: .orange,
                titleKey: "icloud.privacy.network.title",
                detailKey: "icloud.privacy.network.detail"
            )

            privacyRow(
                symbol: "lock.icloud.fill",
                color: .blue,
                titleKey: "icloud.privacy.database.title",
                detailKey: "icloud.privacy.database.detail"
            )

            privacyRow(
                symbol: "iphone.slash",
                color: .green,
                titleKey: "icloud.privacy.offline.title",
                detailKey: "icloud.privacy.offline.detail"
            )
        }
    }

    private var relaunchNoticeSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("icloud.relaunch.banner.title")
                        .font(.subheadline.weight(.semibold))
                    Text("icloud.relaunch.banner.message")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func privacyRow(
        symbol: String,
        color: Color,
        titleKey: LocalizedStringKey,
        detailKey: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(titleKey)
                    .font(.subheadline.weight(.semibold))
                Text(detailKey)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

#Preview {
    NavigationStack {
        CloudSyncSettingsView()
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

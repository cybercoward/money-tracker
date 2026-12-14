import SwiftData
import SwiftUI

/// Personalization hub: owner display name & live monogram, accent theme picker, stealth display controls, and 1-tap Indonesian wallet presets.
@MainActor
struct PersonalizationView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context

    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var catalogViewModel = CatalogViewModel()

    init() {}

    private let themeColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 94), spacing: 12)
    ]

    var body: some View {
        @Bindable var settings = environment.settings

        List {
            profileHeaderSection(settings: settings)
            accentThemeSection(settings: settings)
            privacyDisplaySection(settings: settings)
            walletPresetsSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("personalization.title")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            "accounts.error.title",
            isPresented: Binding(
                get: { catalogViewModel.errorMessage != nil },
                set: { if !$0 { catalogViewModel.errorMessage = nil } }
            )
        ) {
            Button("action.ok", role: .cancel) {
                catalogViewModel.errorMessage = nil
            }
        } message: {
            if let errorMessage = catalogViewModel.errorMessage {
                Text(errorMessage)
            }
        }
    }

    // MARK: - Profile Header

    private func profileHeaderSection(settings: SettingsStore) -> some View {
        @Bindable var bindableSettings = settings

        return Section {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(environment.settings.appTheme.color)
                        .frame(width: 72, height: 72)

                    Text(Personalization.initials(for: environment.settings.ownerName))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .accessibilityHidden(true)

                Text(Personalization.greeting(ownerName: environment.settings.ownerName))
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)

            HStack(spacing: 12) {
                Label("personalization.name.label", systemImage: "person.text.rectangle")
                    .foregroundStyle(Color.primary)

                Spacer(minLength: 8)

                TextField("personalization.name.placeholder", text: $bindableSettings.ownerName)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
            }
        } header: {
            Text("personalization.section.profile")
        } footer: {
            Text("personalization.profile.footnote")
        }
    }

    // MARK: - Accent Theme

    private func accentThemeSection(settings: SettingsStore) -> some View {
        Section("personalization.section.theme") {
            LazyVGrid(columns: themeColumns, spacing: 12) {
                ForEach(AppTheme.allCases) { theme in
                    let isSelected = settings.appTheme == theme

                    Button {
                        guard settings.appTheme != theme else { return }
                        settings.appTheme = theme
                        Haptics.selection()
                    } label: {
                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(theme.color)
                                    .frame(width: 38, height: 38)

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                            }

                            Text(theme.displayName)
                                .font(.caption.weight(isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isSelected ? theme.color.opacity(0.12) : Color(.tertiarySystemGroupedBackground))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isSelected ? theme.color : Color.clear, lineWidth: 2)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Privacy Display

    private func privacyDisplaySection(settings: SettingsStore) -> some View {
        @Bindable var bindableSettings = settings

        return Section {
            Toggle(isOn: $bindableSettings.areBalancesHidden) {
                Label("personalization.stealth.toggle", systemImage: "eye.slash.fill")
            }
            .onChange(of: environment.settings.areBalancesHidden) { _, _ in
                Haptics.selection()
            }

            Toggle(isOn: $bindableSettings.blockScreenCapture) {
                Label("security.screencapture.toggle", systemImage: "rectangle.inset.filled.and.person.filled")
            }
            .onChange(of: environment.settings.blockScreenCapture) { _, _ in
                Haptics.selection()
            }
        } header: {
            Text("personalization.section.privacy")
        } footer: {
            Text("personalization.stealth.footnote")
        }
    }

    // MARK: - Quick-Add Popular Indonesian Wallets

    private var walletPresetsSection: some View {
        Section {
            ForEach(Personalization.walletPresets) { preset in
                let isAdded = accounts.contains {
                    $0.name.localizedCaseInsensitiveCompare(preset.name) == .orderedSame
                }

                HStack(spacing: 12) {
                    Image(systemName: preset.type.symbolName)
                        .font(.headline)
                        .foregroundStyle(environment.settings.appTheme.color)
                        .frame(width: 36, height: 36)
                        .background(
                            environment.settings.appTheme.color.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(preset.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.primary)

                        Text("\(preset.type.displayName) • \(preset.currencyCode)")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }

                    Spacer()

                    if isAdded {
                        Label("personalization.preset.added", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.secondary)
                    } else {
                        Button {
                            if catalogViewModel.saveAccount(
                                existing: nil,
                                name: preset.name,
                                type: preset.type,
                                openingBalanceText: "0",
                                currencyCode: preset.currencyCode,
                                allAccounts: accounts,
                                in: context
                            ) {
                                Haptics.success()
                            } else {
                                Haptics.error()
                            }
                        } label: {
                            Label("personalization.preset.add", systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(environment.settings.appTheme.color)
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("personalization.section.presets")
        } footer: {
            Text("personalization.presets.footnote")
        }
    }
}

#Preview {
    NavigationStack {
        PersonalizationView()
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

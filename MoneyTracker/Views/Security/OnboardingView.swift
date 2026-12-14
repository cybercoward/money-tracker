import SwiftData
import SwiftUI

/// Personalized first-launch welcome and one-tap wallet setup crafted for William.
@MainActor
struct OnboardingView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var selectedPresetIDs: Set<String> = ["bca", "gopay"]

    private let themeColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 84), spacing: 10)
    ]

    var body: some View {
        @Bindable var settings = environment.settings
        let themeColor = environment.settings.appTheme.color

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    heroHeader(themeColor: themeColor)
                    profileAndThemeCard(settings: settings)
                    walletPresetsCard(themeColor: themeColor)
                    securityBadgeCard(themeColor: themeColor)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("onboarding.action.skip") {
                        skipOnboarding()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomActionBar
            }
        }
        .tint(themeColor)
    }

    // MARK: - Hero Header

    private func heroHeader(themeColor: Color) -> some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(themeColor.opacity(0.16))
                    .frame(width: 96, height: 96)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [themeColor, themeColor.opacity(0.8)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 80, height: 80)

                Text(Personalization.initials(for: environment.settings.ownerName))
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
            }
            .accessibilityHidden(true)

            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(themeColor)
                Text(Personalization.greeting(ownerName: environment.settings.ownerName))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(themeColor)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(themeColor.opacity(0.14))
            )

            Text("onboarding.welcome.title")
                .font(.title2.bold())
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)

            Text("onboarding.welcome.subtitle")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    // MARK: - Profile & Accent Theme

    private func profileAndThemeCard(settings: SettingsStore) -> some View {
        @Bindable var bindableSettings = settings

        return VStack(alignment: .leading, spacing: 16) {
            Label("onboarding.profile.title", systemImage: "person.crop.circle.badge.checkmark")
                .font(.headline)
                .foregroundStyle(Color.primary)

            VStack(alignment: .leading, spacing: 6) {
                Text("personalization.name.label")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.secondary)

                HStack(spacing: 10) {
                    Image(systemName: "person.text.rectangle")
                        .foregroundStyle(settings.appTheme.color)
                        .accessibilityHidden(true)

                    TextField("personalization.name.placeholder", text: $bindableSettings.ownerName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(.tertiarySystemGroupedBackground))
                )
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("personalization.section.theme")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.secondary)

                LazyVGrid(columns: themeColumns, spacing: 10) {
                    ForEach(AppTheme.allCases) { theme in
                        let isSelected = settings.appTheme == theme

                        Button {
                            guard settings.appTheme != theme else { return }
                            settings.appTheme = theme
                            Haptics.selection()
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(theme.color)
                                        .frame(width: 34, height: 34)

                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.white)
                                    }
                                }

                                Text(theme.displayName)
                                    .font(.caption2.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? theme.color.opacity(0.14)
                                            : Color(.tertiarySystemGroupedBackground)
                                    )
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
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    // MARK: - Popular Indonesian Banks & E-Wallets

    private func walletPresetsCard(themeColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Label("onboarding.wallets.title", systemImage: "wallet.pass.fill")
                    .font(.headline)
                    .foregroundStyle(Color.primary)

                Text("onboarding.wallets.subtitle")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 8) {
                ForEach(Personalization.walletPresets) { preset in
                    let alreadyAdded = accounts.contains {
                        $0.name.localizedCaseInsensitiveCompare(preset.name) == .orderedSame
                    }
                    let isSelected = alreadyAdded || selectedPresetIDs.contains(preset.id)

                    Button {
                        guard !alreadyAdded else { return }
                        if selectedPresetIDs.contains(preset.id) {
                            selectedPresetIDs.remove(preset.id)
                        } else {
                            selectedPresetIDs.insert(preset.id)
                        }
                        Haptics.selection()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: preset.type.symbolName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(themeColor)
                                .frame(width: 36, height: 36)
                                .background(
                                    themeColor.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.primary)

                                Text("\(preset.type.displayName) • \(preset.currencyCode)")
                                    .font(.caption)
                                    .foregroundStyle(Color.secondary)
                            }

                            Spacer()

                            if alreadyAdded {
                                Label("personalization.preset.added", systemImage: "checkmark.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.secondary)
                            } else {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? themeColor : Color.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    isSelected
                                        ? themeColor.opacity(0.1)
                                        : Color(.tertiarySystemGroupedBackground)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    isSelected ? themeColor.opacity(0.45) : Color.clear,
                                    lineWidth: 1.5
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(alreadyAdded)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    // MARK: - Security & Privacy Badge Card

    private func securityBadgeCard(themeColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("onboarding.security.title", systemImage: "lock.shield.fill")
                .font(.headline)
                .foregroundStyle(Color.primary)

            securityBadgeRow(
                symbol: "checkmark.shield.fill",
                tint: .green,
                text: "onboarding.security.offline"
            )

            securityBadgeRow(
                symbol: "internaldrive.fill",
                tint: themeColor,
                text: "onboarding.security.encryption"
            )

            securityBadgeRow(
                symbol: "faceid",
                tint: .blue,
                text: "onboarding.security.biometrics"
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func securityBadgeRow(
        symbol: String,
        tint: Color,
        text: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.14), in: Circle())
                .accessibilityHidden(true)

            Text(text)
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Bottom CTA

    private var bottomActionBar: some View {
        VStack(spacing: 0) {
            Divider()

            Button {
                completeOnboarding()
            } label: {
                Text("onboarding.action.start")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(.ultraThinMaterial)
    }

    // MARK: - Actions

    private func completeOnboarding() {
        let catalog = CatalogViewModel()
        var currentAccounts = accounts

        for preset in Personalization.walletPresets where selectedPresetIDs.contains(preset.id) {
            let alreadyExists = currentAccounts.contains {
                $0.name.localizedCaseInsensitiveCompare(preset.name) == .orderedSame
            }
            guard !alreadyExists else { continue }

            if catalog.saveAccount(
                existing: nil,
                name: preset.name,
                type: preset.type,
                openingBalanceText: "0",
                currencyCode: preset.currencyCode,
                allAccounts: currentAccounts,
                in: context
            ) {
                if let refreshed = try? context.fetch(FetchDescriptor<Account>()) {
                    currentAccounts = refreshed
                }
            }
        }

        environment.settings.hasCompletedOnboarding = true
        Haptics.success()
        dismiss()
    }

    private func skipOnboarding() {
        Haptics.selection()
        environment.settings.hasCompletedOnboarding = true
        dismiss()
    }
}

#Preview {
    OnboardingView()
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
        .modelContainer(SampleData.container)
}

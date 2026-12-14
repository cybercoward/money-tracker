import SwiftUI
import SwiftData

/// Searchable ISO currency picker for the app's default currency, noting no FX conversion occurs.
@MainActor
struct CurrencyPickerView: View {
    @Environment(AppEnvironment.self) private var environment

    @State private var searchText = ""

    private let allCurrencies = CurrencyCatalog.all()

    private var filteredCurrencies: [CurrencyCatalog.Item] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return allCurrencies }
        return allCurrencies.filter {
            $0.code.localizedCaseInsensitiveContains(query)
                || $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(filteredCurrencies) { item in
                    let isSelected = item.code == environment.settings.currencyCode
                    Button {
                        guard !isSelected else { return }
                        environment.settings.currencyCode = item.code
                        Haptics.selection()
                    } label: {
                        HStack(spacing: 12) {
                            Text(item.code)
                                .font(.subheadline.weight(.semibold))
                                .monospaced()
                                .frame(width: 48, alignment: .leading)
                                .foregroundStyle(.primary)

                            Text(item.name)
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Spacer()

                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            } header: {
                Text("currency.picker.header")
            } footer: {
                Text("currency.picker.nofx.footnote")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("settings.currency")
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "currency.picker.search.prompt"
        )
    }
}

#Preview {
    NavigationStack {
        CurrencyPickerView()
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

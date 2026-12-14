import SwiftUI
import SwiftData

/// Locale-aware decimal input field with live input filtering and formatted currency preview.
@MainActor
struct AmountField: View {
    @Binding private var text: String
    private let currencyCode: String
    @FocusState private var isFocused: Bool

    private nonisolated static let maxInputLength = 15

    init(text: Binding<String>, currencyCode: String) {
        self._text = text
        self.currencyCode = currencyCode.uppercased()
    }

    private var formatter: CurrencyFormatter {
        CurrencyFormatter(currencyCode: currencyCode)
    }

    private var fractionDigits: Int {
        CurrencyFormatter.fractionDigits(for: currencyCode)
    }

    private var decimalSeparator: String {
        formatter.locale.decimalSeparator ?? "."
    }

    private var parsedAmount: Decimal? {
        formatter.parse(text)
    }

    private var quickDenominations: [(label: String, delta: Decimal)] {
        if currencyCode == "IDR" {
            return [
                ("+10rb", Decimal(10_000)),
                ("+50rb", Decimal(50_000)),
                ("+100rb", Decimal(100_000)),
                ("+500rb", Decimal(500_000)),
                ("+1jt", Decimal(1_000_000))
            ]
        } else if fractionDigits == 0 {
            return [
                ("+100", Decimal(100)),
                ("+1K", Decimal(1_000)),
                ("+5K", Decimal(5_000)),
                ("+10K", Decimal(10_000))
            ]
        } else {
            return [
                ("+10", Decimal(10)),
                ("+50", Decimal(50)),
                ("+100", Decimal(100)),
                ("+500", Decimal(500))
            ]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(currencyCode)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(.tertiarySystemFill)))
                    .accessibilityHidden(true)

                TextField("0", text: $text)
                    .focused($isFocused)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .keyboardType(fractionDigits == 0 ? .numberPad : .decimalPad)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel(Text("amount.field.label"))
                    .accessibilityValue(Text(formatter.string(from: parsedAmount ?? 0)))

                if !text.isEmpty {
                    Button {
                        text = ""
                        Haptics.selection()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("amount.clear"))
                }
            }

            Text(formatter.string(from: parsedAmount ?? 0))
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(parsedAmount != nil ? .secondary : .tertiary)
                .accessibilityHidden(true)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickDenominations, id: \.label) { chip in
                        Button {
                            let newTotal = min((parsedAmount ?? 0) + chip.delta, InputValidator.maxAmount)
                            text = formatter.editableString(from: newTotal)
                            Haptics.tap()
                        } label: {
                            Text(verbatim: chip.label)
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(Color.accentColor.opacity(0.12))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            let filtered = Self.sanitizeInput(
                text,
                fractionDigits: fractionDigits,
                decimalSeparator: decimalSeparator
            )
            if filtered != text {
                text = filtered
            }
        }
        .onChange(of: text) { _, newValue in
            let filtered = Self.sanitizeInput(
                newValue,
                fractionDigits: fractionDigits,
                decimalSeparator: decimalSeparator
            )
            if filtered != newValue {
                text = filtered
            }
        }
        .onChange(of: currencyCode) { _, _ in
            let filtered = Self.sanitizeInput(
                text,
                fractionDigits: fractionDigits,
                decimalSeparator: decimalSeparator,
                truncateDisallowedDecimals: true
            )
            if filtered != text {
                text = filtered
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if isFocused {
                    Spacer()
                    Button("action.done") {
                        isFocused = false
                    }
                }
            }
        }
    }

    /// Filters raw user input to ASCII digits and at most one locale decimal separator,
    /// enforcing currency fraction precision and the 15-character cap.
    nonisolated static func sanitizeInput(
        _ raw: String,
        fractionDigits: Int,
        decimalSeparator: String,
        truncateDisallowedDecimals: Bool = false
    ) -> String {
        let sepChar = decimalSeparator.first ?? "."
        var result = ""
        var hasDecimal = false
        var currentFractionDigits = 0

        for char in raw {
            if result.count >= maxInputLength { break }

            if char.isASCII && char.isNumber {
                if hasDecimal {
                    guard currentFractionDigits < fractionDigits else { continue }
                    currentFractionDigits += 1
                }
                result.append(char)
            } else if char == sepChar {
                if fractionDigits == 0 {
                    if truncateDisallowedDecimals {
                        break
                    }
                    continue
                }
                guard !hasDecimal else { continue }
                if result.isEmpty {
                    result.append("0")
                }
                guard result.count < maxInputLength else { break }
                hasDecimal = true
                result.append(sepChar)
            }
        }

        return result
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State private var idrText = "250000"
        @State private var usdText = "42.50"

        var body: some View {
            Form {
                Section("IDR") {
                    AmountField(text: $idrText, currencyCode: "IDR")
                }
                Section("USD") {
                    AmountField(text: $usdText, currencyCode: "USD")
                }
            }
        }
    }

    return PreviewWrapper()
        .modelContainer(SampleData.container)
        .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
}

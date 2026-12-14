import SwiftUI
import LocalAuthentication

/// Lock screen with a custom numeric keypad.
///
/// A custom keypad (instead of a system text field) keeps the passcode out of the keyboard
/// cache / autocorrect / predictive text, and lets us show lockout state inline.
@MainActor
struct LockView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase

    @State private var entry = ""
    @State private var message: String?
    @State private var lockoutRemaining = 0
    @State private var shakes = 0

    private let length = InputValidator.passcodeLength
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 20), count: 3)

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 20)
            Image(systemName: "lock.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("lock.title")
                .font(.title2.bold())

            HStack(spacing: 16) {
                ForEach(0..<length, id: \.self) { index in
                    Circle()
                        .strokeBorder(.primary, lineWidth: 1.5)
                        .background(Circle().fill(index < entry.count ? Color.primary : Color.clear))
                        .frame(width: 16, height: 16)
                }
            }
            .modifier(ShakeEffect(animatableData: CGFloat(shakes)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("lock.entered \(entry.count) \(length)"))

            Text(statusText)
                .font(.footnote)
                .foregroundStyle(lockoutRemaining > 0 ? Color.red : Color.secondary)
                .frame(minHeight: 36)
                .multilineTextAlignment(.center)
                .accessibilityLive()

            keypad
            Spacer(minLength: 20)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .task {
            refreshLockout()
            if scenePhase == .active { await environment.auth.unlockWithBiometrics() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await environment.auth.unlockWithBiometrics() }
            }
        }
        .task(id: lockoutRemaining > 0) {
            while lockoutRemaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                refreshLockout()
            }
        }
    }

    private var statusText: String {
        if lockoutRemaining > 0 {
            return String(localized: "lock.lockedOut \(lockoutRemaining)")
        }
        return message ?? String(localized: "lock.enterPasscode")
    }

    private var keypad: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(1...9, id: \.self) { digit in
                digitButton(String(digit))
            }
            biometricButton
            digitButton("0")
            Button {
                guard !entry.isEmpty else { return }
                entry.removeLast()
                Haptics.selection()
            } label: {
                Image(systemName: "delete.left")
                    .font(.title2)
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .accessibilityLabel(Text("lock.delete"))
        }
        .disabled(lockoutRemaining > 0)
    }

    private func digitButton(_ digit: String) -> some View {
        Button {
            append(digit)
        } label: {
            Text(digit)
                .font(.title.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Circle().fill(Color(.secondarySystemBackground)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(digit))
    }

    @ViewBuilder
    private var biometricButton: some View {
        if environment.settings.isBiometricsEnabled, environment.auth.isBiometryAvailable {
            Button {
                Task { await environment.auth.unlockWithBiometrics() }
            } label: {
                Image(systemName: biometricSymbol)
                    .font(.title)
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .accessibilityLabel(Text("lock.useBiometrics"))
        } else {
            Color.clear.frame(height: 64)
        }
    }

    private var biometricSymbol: String {
        switch environment.auth.biometryType {
        case .faceID: "faceid"
        case .opticID: "opticid"
        default: "touchid"
        }
    }

    private func append(_ digit: String) {
        guard entry.count < length, lockoutRemaining == 0 else { return }
        entry.append(digit)
        Haptics.tap()
        guard entry.count == length else { return }

        let attempt = entry
        entry = ""
        switch environment.auth.verifyPasscode(attempt) {
        case .success:
            Haptics.success()
        case .wrong(let remaining):
            Haptics.error()
            withAnimation(.default) { shakes += 1 }
            message = String(localized: "lock.wrong \(remaining)")
        case .lockedOut:
            Haptics.error()
            withAnimation(.default) { shakes += 1 }
            refreshLockout()
        }
    }

    private func refreshLockout() {
        if let until = environment.settings.lockoutUntil, until > Date() {
            lockoutRemaining = Int(until.timeIntervalSinceNow.rounded(.up))
        } else {
            lockoutRemaining = 0
        }
    }
}

private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(animatableData * .pi * 3), y: 0))
    }
}

private extension View {
    /// Announces changes of this text to VoiceOver.
    func accessibilityLive() -> some View {
        accessibilityAddTraits(.updatesFrequently)
    }
}

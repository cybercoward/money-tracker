import Foundation
import Observation

enum SecurityFormError: LocalizedError {
    case passcodeMismatch
    case wrongPasscode
    case biometricsUnavailable

    var errorDescription: String? {
        switch self {
        case .passcodeMismatch: String(localized: "security.error.mismatch")
        case .wrongPasscode: String(localized: "security.error.wrongPasscode")
        case .biometricsUnavailable: String(localized: "security.error.biometricsUnavailable")
        }
    }
}

/// Drives the security settings screen: set / change / remove the passcode, biometrics.
@MainActor
@Observable
final class SecuritySettingsViewModel {
    let auth: AuthService
    var errorMessage: String?

    init(auth: AuthService) {
        self.auth = auth
    }

    func setUpPasscode(_ passcode: String, confirm: String) -> Bool {
        do {
            guard passcode == confirm else { throw SecurityFormError.passcodeMismatch }
            try auth.setPasscode(passcode)
            try auth.enableLock()
            errorMessage = nil
            return true
        } catch {
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    func changePasscode(current: String, new: String, confirm: String) -> Bool {
        do {
            guard auth.confirmPasscode(current) else { throw SecurityFormError.wrongPasscode }
            guard new == confirm else { throw SecurityFormError.passcodeMismatch }
            try auth.setPasscode(new)
            errorMessage = nil
            return true
        } catch {
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    /// Turning the lock off requires the current passcode so a borrowed unlocked phone
    /// cannot silently remove protection.
    func disableLock(current: String) -> Bool {
        guard auth.confirmPasscode(current) else {
            errorMessage = SecurityFormError.wrongPasscode.errorDescription
            return false
        }
        auth.disableLock()
        errorMessage = nil
        return true
    }

    func setBiometrics(_ enabled: Bool) async {
        if enabled {
            guard auth.isBiometryAvailable else {
                errorMessage = SecurityFormError.biometricsUnavailable.errorDescription
                return
            }
            if await auth.enableBiometrics() { errorMessage = nil }
        } else {
            auth.settings.isBiometricsEnabled = false
            auth.settings.biometricDomainState = nil
        }
    }
}

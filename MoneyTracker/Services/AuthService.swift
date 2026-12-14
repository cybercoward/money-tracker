import Foundation
import LocalAuthentication
import Observation
import SwiftUI

enum PasscodeResult: Equatable {
    case success
    case wrong(attemptsBeforeLockout: Int)
    case lockedOut(secondsRemaining: Int)
}

/// App lock: biometrics first, in-app passcode as fallback.
///
/// Security decisions:
/// - Biometrics use `.deviceOwnerAuthenticationWithBiometrics` only; the fallback is our
///   own passcode, so the app never silently accepts the device passcode (anyone who
///   shoulder-surfed it could otherwise open the finance data).
/// - The passcode is stored as a salted PBKDF2-SHA256 hash and compared in constant time.
/// - Brute force is throttled with an exponentially growing, persisted lockout.
/// - Biometric enrolment changes (a new fingerprint/face) invalidate biometric unlock until
///   the user re-enables it after entering the passcode.
/// - Auto-lock timing uses a monotonic clock, so changing the system date has no effect.
@MainActor
@Observable
final class AuthService {
    private(set) var isLocked: Bool
    let settings: SettingsStore

    @ObservationIgnored private var backgroundedAt: TimeInterval?
    /// Prevents overlapping Face ID prompts (e.g. `.task` and a scene-phase change both
    /// firing at launch), which would wake the TrueDepth camera twice.
    @ObservationIgnored private var isEvaluatingBiometrics = false
    /// Hardware capabilities don't change while the app runs; cache them instead of
    /// creating a new `LAContext` on every SwiftUI redraw of the lock screen.
    @ObservationIgnored private var cachedBiometryType: LABiometryType?
    @ObservationIgnored private var cachedBiometryAvailable: Bool?

    static let pbkdf2Iterations = 210_000
    static let freeAttempts = 5
    static let maxLockoutSeconds = 3_600

    init(settings: SettingsStore) {
        self.settings = settings
        // Start locked whenever locking is configured: a cold launch is always gated.
        self.isLocked = settings.isLockEnabled && settings.hasPasscode
    }

    // MARK: Lock state

    func lock() {
        guard settings.isLockEnabled, settings.hasPasscode else { return }
        isLocked = true
    }

    private func unlock() {
        settings.failedAttempts = 0
        settings.lockoutUntil = nil
        isLocked = false
    }

    func scenePhaseChanged(to phase: ScenePhase) {
        guard settings.isLockEnabled, settings.hasPasscode else { return }
        switch phase {
        case .background:
            if settings.autoLockSeconds == 0 {
                isLocked = true
            } else {
                backgroundedAt = Crypto.monotonicSeconds()
            }
        case .active:
            // Refresh biometric availability once per foreground activation (e.g. if user enrolled in iOS Settings).
            cachedBiometryAvailable = nil
            cachedBiometryType = nil
            if let started = backgroundedAt,
               Crypto.monotonicSeconds() - started >= TimeInterval(settings.autoLockSeconds) {
                isLocked = true
            }
            backgroundedAt = nil
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    // MARK: Biometrics

    var biometryType: LABiometryType {
        if let cachedBiometryType { return cachedBiometryType }
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        cachedBiometryType = context.biometryType
        return context.biometryType
    }

    var isBiometryAvailable: Bool {
        if let cachedBiometryAvailable { return cachedBiometryAvailable }
        let context = LAContext()
        var error: NSError?
        let available = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        cachedBiometryAvailable = available
        cachedBiometryType = context.biometryType
        return available
    }

    /// Attempts to unlock with Face ID / Touch ID. Returns true on success.
    @discardableResult
    func unlockWithBiometrics() async -> Bool {
        guard isLocked, !isEvaluatingBiometrics,
              settings.isBiometricsEnabled, isBiometryAvailable else { return false }
        isEvaluatingBiometrics = true
        defer { isEvaluatingBiometrics = false }
        let context = LAContext()
        context.localizedFallbackTitle = String(localized: "lock.usePasscode")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        // Reject if the set of enrolled biometrics changed since the user enabled it.
        if let saved = settings.biometricDomainState,
           let current = context.evaluatedPolicyDomainState,
           saved != current {
            settings.isBiometricsEnabled = false
            settings.biometricDomainState = nil
            AppLogger.security.notice("Biometric enrolment changed; biometric unlock disabled")
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: String(localized: "lock.reason")
            )
            if ok { unlock() }
            return ok
        } catch {
            AppLogger.logFailure(AppLogger.security, "Biometric evaluation", error: error)
            return false
        }
    }

    /// Enables biometric unlock after proving the user can authenticate right now.
    func enableBiometrics() async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: String(localized: "lock.enableReason")
            )
            guard ok else { return false }
            settings.biometricDomainState = context.evaluatedPolicyDomainState
            settings.isBiometricsEnabled = true
            return true
        } catch {
            AppLogger.logFailure(AppLogger.security, "Enabling biometrics", error: error)
            return false
        }
    }

    // MARK: Passcode

    func setPasscode(_ passcode: String) throws {
        let valid = try InputValidator.validatePasscode(passcode)
        let salt = try Crypto.randomBytes(16)
        let hash = try Crypto.pbkdf2(
            password: valid, salt: salt, iterations: Self.pbkdf2Iterations
        )
        try settings.savePasscode(salt: salt, hash: hash)
        settings.failedAttempts = 0
        settings.lockoutUntil = nil
    }

    /// Turns the lock on. Requires a passcode to exist so the user can never be locked out.
    func enableLock() throws {
        guard settings.hasPasscode else { throw ValidationError.invalidPasscode }
        settings.isLockEnabled = true
    }

    func disableLock() {
        settings.isLockEnabled = false
        settings.isBiometricsEnabled = false
        settings.clearPasscode()
        isLocked = false
    }

    func verifyPasscode(_ candidate: String) -> PasscodeResult {
        if let until = settings.lockoutUntil, until > Date() {
            return .lockedOut(secondsRemaining: Int(until.timeIntervalSinceNow.rounded(.up)))
        }
        guard let record = settings.passcodeRecord,
              let hash = try? Crypto.pbkdf2(
                password: candidate, salt: record.salt, iterations: Self.pbkdf2Iterations
              ),
              Crypto.constantTimeEqual(hash, record.hash)
        else {
            return registerFailure()
        }
        unlock()
        return .success
    }

    /// Verifies without changing lock state; used before sensitive settings changes.
    func confirmPasscode(_ candidate: String) -> Bool {
        guard let record = settings.passcodeRecord,
              let hash = try? Crypto.pbkdf2(
                password: candidate, salt: record.salt, iterations: Self.pbkdf2Iterations
              )
        else { return false }
        return Crypto.constantTimeEqual(hash, record.hash)
    }

    private func registerFailure() -> PasscodeResult {
        let failures = settings.failedAttempts + 1
        settings.failedAttempts = failures
        if failures >= Self.freeAttempts {
            let exponent = min(failures - Self.freeAttempts, 7)
            let delay = min(30 * (1 << exponent), Self.maxLockoutSeconds)
            settings.lockoutUntil = Date().addingTimeInterval(TimeInterval(delay))
            return .lockedOut(secondsRemaining: delay)
        }
        return .wrong(attemptsBeforeLockout: Self.freeAttempts - failures)
    }
}

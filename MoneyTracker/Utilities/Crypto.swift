import Foundation
import CommonCrypto
import Security

enum CryptoError: Error {
    case randomFailed
    case derivationFailed
    case invalidFormat
    case decryptionFailed
}

/// Small, audited-primitives-only helpers (no hand-rolled crypto).
enum Crypto {
    /// Cryptographically secure random bytes from the system CSPRNG.
    static func randomBytes(_ count: Int) throws -> Data {
        guard count > 0 else { throw CryptoError.randomFailed }
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else {
            throw CryptoError.randomFailed
        }
        return Data(bytes)
    }

    /// PBKDF2-HMAC-SHA256. Slows brute force of low-entropy secrets (passcodes, passphrases).
    /// Enforces non-empty salt, >= 100,000 iterations, and >= 16-byte output key length.
    static func pbkdf2(
        password: String,
        salt: Data,
        iterations: Int,
        keyLength: Int = 32
    ) throws -> Data {
        guard !salt.isEmpty, iterations >= 100_000, keyLength >= 16 else {
            throw CryptoError.derivationFailed
        }
        var derived = [UInt8](repeating: 0, count: keyLength)
        let passwordLength = password.utf8.count
        let status = salt.withUnsafeBytes { saltBuffer -> Int32 in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                password,
                passwordLength,
                saltBuffer.bindMemory(to: UInt8.self).baseAddress,
                salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                UInt32(iterations),
                &derived,
                keyLength
            )
        }
        guard status == kCCSuccess else { throw CryptoError.derivationFailed }
        return Data(derived)
    }

    /// Compares without early exit so timing does not reveal how many bytes matched.
    static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(lhs, rhs) { difference |= a ^ b }
        return difference == 0
    }

    /// Monotonic clock that keeps counting while the device sleeps and ignores wall-clock
    /// changes. Used for auto-lock so changing the system date cannot extend a session.
    static func monotonicSeconds() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
    }
}

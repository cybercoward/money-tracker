import Foundation
import Security

/// Abstraction so tests and previews can use an in-memory store.
protocol SecureStore: AnyObject {
    func data(for key: String) -> Data?
    func set(_ data: Data, for key: String) throws
    func remove(_ key: String)
}

enum KeychainError: Error {
    case unhandled(OSStatus)
}

/// Keychain-backed store (generic passwords).
///
/// Security decisions:
/// - Items use `kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly`: only readable while the
///   device is unlocked, only if a device passcode exists, never migrated to another
///   device or included in backups.
/// - If the device has no passcode that class cannot be written; we then fall back to
///   `WhenUnlockedThisDeviceOnly` (still device-bound) rather than losing settings.
///   The Settings screen warns the user when no device passcode is set.
final class KeychainStore: SecureStore {
    private let service: String

    init(service: String = Bundle.main.bundleIdentifier ?? "com.william.MoneyTracker") {
        self.service = service
    }

    private func baseQuery(_ key: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key
        ]
    }

    func data(for key: String) -> Data? {
        var query = baseQuery(key)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    func set(_ data: Data, for key: String) throws {
        let update: [CFString: Any] = [kSecValueData: data]
        let updateStatus = SecItemUpdate(baseQuery(key) as CFDictionary, update as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw KeychainError.unhandled(updateStatus) }

        var add = baseQuery(key)
        add[kSecValueData] = data
        add[kSecAttrAccessible] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        var status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess {
            add[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError.unhandled(status) }
    }

    func remove(_ key: String) {
        SecItemDelete(baseQuery(key) as CFDictionary)
    }
}

/// Volatile store for unit tests and SwiftUI previews. Never used in release paths.
final class InMemorySecureStore: SecureStore {
    private var storage: [String: Data] = [:]
    func data(for key: String) -> Data? { storage[key] }
    func set(_ data: Data, for key: String) throws { storage[key] = data }
    func remove(_ key: String) { storage[key] = nil }
}

import Foundation
import SwiftData

/// Builds the SwiftData container with on-disk encryption-at-rest protection.
///
/// Security decisions:
/// - The store lives in Application Support (never Documents, so it is not exposed
///   through the Files app) at an explicit URL we control.
/// - The directory and every file in it get `NSFileProtectionComplete`: the data is
///   encrypted with a key that is discarded shortly after the device locks.
///   Trade-off: nothing can read the database while the device is locked, so recurring
///   generation and notifications only run while the app is in the foreground.
/// - CloudKit is OFF unless the caller explicitly passes a database (see `iCloudSync/`).
enum PersistenceController {

    static let schema = Schema([
        Account.self,
        Category.self,
        MoneyTransaction.self,
        Budget.self,
        RecurringRule.self,
        SavingsGoal.self
    ])

    enum PersistenceError: Error {
        case cannotCreateDirectory
    }

    /// - Parameters:
    ///   - inMemory: for previews and unit tests (no files, no protection needed).
    ///   - cloudKit: `.none` by default. Only the optional iCloud module passes another value.
    static func makeContainer(
        inMemory: Bool = false,
        cloudKit: ModelConfiguration.CloudKitDatabase = .none
    ) throws -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            return try ModelContainer(for: schema, configurations: [config])
        }

        let directory = try protectedStoreDirectory()
        let url = directory.appendingPathComponent("MoneyTracker.store")
        let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: cloudKit)
        let container = try ModelContainer(for: schema, configurations: [config])

        // Re-apply to files SQLite created (main db, -wal, -shm) in case they pre-date protection.
        applyProtection(in: directory)
        return container
    }

    // MARK: - File protection

    private static func protectedStoreDirectory() throws -> URL {
        let fm = FileManager.default
        guard let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw PersistenceError.cannotCreateDirectory
        }
        let directory = base.appendingPathComponent("MoneyTracker", isDirectory: true)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]

        if fm.fileExists(atPath: directory.path) {
            try fm.setAttributes(attributes, ofItemAtPath: directory.path)
        } else {
            try fm.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: attributes
            )
        }
        excludeFromDeviceBackups(directory)
        return directory
    }

    /// Prevents unencrypted iTunes / Finder / iCloud full-device backups from copying the SQLite store.
    static func excludeFromDeviceBackups(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try mutableURL.setResourceValues(values)
        } catch {
            AppLogger.logFailure(AppLogger.persistence, "Excluding directory from device backup", error: error)
        }
    }

    /// Runtime check used by `SecurityAuditService` to verify backup exclusion is active on disk.
    static func isStoreExcludedFromBackup() -> Bool {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return false
        }
        let directory = base.appendingPathComponent("MoneyTracker", isDirectory: true)
        return (try? directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true
    }

    private static func applyProtection(in directory: URL) {
        let fm = FileManager.default
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
        guard let files = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in files {
            let path = directory.appendingPathComponent(name).path
            do {
                try fm.setAttributes(attributes, ofItemAtPath: path)
            } catch {
                AppLogger.persistence.error("Could not apply file protection (\(String(describing: type(of: error)), privacy: .public))")
            }
        }
    }
}

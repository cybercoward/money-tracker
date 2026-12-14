import Foundation
import CryptoKit

enum ExportError: LocalizedError, Equatable {
    case weakPassphrase
    case writeFailed
    case wrongPassphraseOrCorrupt

    var errorDescription: String? {
        switch self {
        case .weakPassphrase: String(localized: "export.error.weakPassphrase")
        case .writeFailed: String(localized: "export.error.writeFailed")
        case .wrongPassphraseOrCorrupt: String(localized: "export.error.decrypt")
        }
    }
}

/// Prepares export files for ShareLink / Mail and optionally encrypts them.
///
/// Why encrypt: a CSV sent by email (or dropped in iCloud Drive) is readable by every server
/// and device it touches. An encrypted export is useless to anyone without the passphrase.
///
/// Encrypted file layout (`.mtenc`):
///   `"MTENC1"` (6 bytes) ‖ salt (16) ‖ AES-GCM combined box (12-byte nonce ‖ ciphertext ‖ 16-byte tag)
/// - Key: PBKDF2-HMAC-SHA256, 310 000 iterations, 32 bytes, random salt per file.
/// - Cipher: AES-256-GCM (authenticated). Magic + salt are bound as associated data, so
///   tampering with the header fails authentication.
/// - Wrong passphrase and corrupted file are indistinguishable (one generic error).
enum SecureExportService {
    static let magic = Data("MTENC1".utf8)
    static let saltLength = 16
    static let iterations = 310_000
    static let minPassphraseLength = 8
    static let fileExtension = "mtenc"

    // MARK: Encryption

    static func encrypt(_ plaintext: Data, passphrase: String) throws -> Data {
        guard passphrase.count >= minPassphraseLength else { throw ExportError.weakPassphrase }
        let salt = try Crypto.randomBytes(saltLength)
        let key = SymmetricKey(data: try Crypto.pbkdf2(password: passphrase, salt: salt, iterations: iterations))
        let header = magic + salt
        let box = try AES.GCM.seal(plaintext, using: key, authenticating: header)
        guard let combined = box.combined else { throw CryptoError.invalidFormat }
        return header + combined
    }

    static func decrypt(_ file: Data, passphrase: String) throws -> Data {
        let headerLength = magic.count + saltLength
        guard file.count >= headerLength + 28, file.prefix(magic.count) == magic else {
            throw ExportError.wrongPassphraseOrCorrupt
        }
        let header = file.prefix(headerLength)
        let salt = file.dropFirst(magic.count).prefix(saltLength)
        let combined = file.dropFirst(headerLength)
        do {
            let key = SymmetricKey(data: try Crypto.pbkdf2(password: passphrase, salt: Data(salt), iterations: iterations))
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: key, authenticating: Data(header))
        } catch {
            throw ExportError.wrongPassphraseOrCorrupt
        }
    }

    static func isEncrypted(_ data: Data) -> Bool {
        data.prefix(magic.count) == magic
    }

    // MARK: Temporary files

    private static var exportDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
    }

    /// Writes `data` to a protected temp file and returns its URL for ShareLink / Mail.
    static func writeTemporaryFile(_ data: Data, baseName: String = "MoneyTracker", fileExtension: String) throws -> URL {
        let fm = FileManager.default
        do {
            try fm.createDirectory(
                at: exportDirectory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            PersistenceController.excludeFromDeviceBackups(exportDirectory)
            let stamp = DateFormatter.exportStamp.string(from: Date())
            let url = exportDirectory.appendingPathComponent("\(baseName)-\(stamp).\(fileExtension)")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch {
            AppLogger.logFailure(AppLogger.csv, "Writing export file", error: error)
            throw ExportError.writeFailed
        }
    }

    /// Deletes every leftover export. Call on launch, after sharing, and when the lock engages.
    static func cleanUp() {
        try? FileManager.default.removeItem(at: exportDirectory)
    }

    /// Builds the file to share: plain CSV, or an encrypted `.mtenc` when a passphrase is given.
    static func prepareExport(csv: String, passphrase: String?) throws -> URL {
        let data = Data(csv.utf8)
        if let passphrase, !passphrase.isEmpty {
            return try writeTemporaryFile(try encrypt(data, passphrase: passphrase), fileExtension: fileExtension)
        }
        return try writeTemporaryFile(data, fileExtension: "csv")
    }
}

private extension DateFormatter {
    static let exportStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}

import XCTest
@testable import MoneyTracker

final class SecureExportServiceTests: XCTestCase {
    private let passphrase = "correct horse battery"
    private let headerLength = SecureExportService.magic.count + SecureExportService.saltLength

    private func assertWrongPassphraseOrCorrupt(
        _ file: Data,
        passphrase: String? = nil,
        message: String = "",
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try SecureExportService.decrypt(file, passphrase: passphrase ?? self.passphrase), message, line: line) { error in
            XCTAssertEqual(error as? ExportError, .wrongPassphraseOrCorrupt, message, line: line)
        }
    }

    private func flipped(_ data: Data, at index: Int) -> Data {
        var copy = data
        copy[copy.startIndex + index] ^= 0x01
        return copy
    }

    func testRoundTrip() throws {
        let plaintext = Data("date,type,amount\r\n2025-03-01,expense,10\r\n".utf8)
        let encrypted = try SecureExportService.encrypt(plaintext, passphrase: passphrase)
        XCTAssertEqual(try SecureExportService.decrypt(encrypted, passphrase: passphrase), plaintext)
    }

    func testRoundTripWithUnicodeAndLargePayload() throws {
        let text = String(repeating: "Kopi ☕ Rp15.000 — résumé\n", count: 5_000)
        let plaintext = Data(text.utf8)
        let encrypted = try SecureExportService.encrypt(plaintext, passphrase: "pässwörd-日本語")
        XCTAssertEqual(try SecureExportService.decrypt(encrypted, passphrase: "pässwörd-日本語"), plaintext)
    }

    func testRoundTripOfEmptyPlaintext() throws {
        let encrypted = try SecureExportService.encrypt(Data(), passphrase: passphrase)
        XCTAssertEqual(try SecureExportService.decrypt(encrypted, passphrase: passphrase), Data())
    }

    func testFileLayout() throws {
        let plaintext = Data("hello".utf8)
        let encrypted = try SecureExportService.encrypt(plaintext, passphrase: passphrase)
        XCTAssertTrue(SecureExportService.isEncrypted(encrypted))
        XCTAssertEqual(encrypted.prefix(6), Data("MTENC1".utf8))
        // header (6 + 16) + nonce (12) + ciphertext + tag (16)
        XCTAssertEqual(encrypted.count, headerLength + 12 + plaintext.count + 16)
        XCTAssertFalse(SecureExportService.isEncrypted(plaintext))
        XCTAssertEqual(SecureExportService.fileExtension, "mtenc")
    }

    func testPlaintextIsNotVisibleInCiphertext() throws {
        let plaintext = Data("SECRET-NOTE-12345".utf8)
        let encrypted = try SecureExportService.encrypt(plaintext, passphrase: passphrase)
        XCTAssertNil(encrypted.range(of: plaintext))
    }

    func testWrongPassphraseFails() throws {
        let encrypted = try SecureExportService.encrypt(Data("secret".utf8), passphrase: passphrase)
        assertWrongPassphraseOrCorrupt(encrypted, passphrase: "wrong passphrase")
        assertWrongPassphraseOrCorrupt(encrypted, passphrase: passphrase + " ")
        assertWrongPassphraseOrCorrupt(encrypted, passphrase: "")
    }

    func testTamperedMagicFails() throws {
        let encrypted = try SecureExportService.encrypt(Data("secret".utf8), passphrase: passphrase)
        assertWrongPassphraseOrCorrupt(flipped(encrypted, at: 0))
    }

    func testTamperedSaltFails() throws {
        let encrypted = try SecureExportService.encrypt(Data("secret".utf8), passphrase: passphrase)
        for index in [SecureExportService.magic.count, headerLength - 1] {
            assertWrongPassphraseOrCorrupt(flipped(encrypted, at: index), message: "salt byte \(index)")
        }
    }

    func testTamperedCiphertextFails() throws {
        let encrypted = try SecureExportService.encrypt(Data("a longer secret message".utf8), passphrase: passphrase)
        // nonce, first ciphertext byte, last ciphertext byte, and the final tag byte
        for index in [headerLength, headerLength + 12, encrypted.count - 17, encrypted.count - 1] {
            assertWrongPassphraseOrCorrupt(flipped(encrypted, at: index), message: "byte \(index)")
        }
    }

    func testTruncatedOrExtendedFileFails() throws {
        let encrypted = try SecureExportService.encrypt(Data("secret".utf8), passphrase: passphrase)
        assertWrongPassphraseOrCorrupt(encrypted.dropLast())
        assertWrongPassphraseOrCorrupt(Data(encrypted.prefix(headerLength)))
        assertWrongPassphraseOrCorrupt(Data(encrypted.prefix(10)))
        assertWrongPassphraseOrCorrupt(Data())
        assertWrongPassphraseOrCorrupt(encrypted + Data([0x00]))
    }

    func testGarbageWithoutMagicFails() {
        assertWrongPassphraseOrCorrupt(Data(repeating: 0x41, count: 200))
    }

    func testWeakPassphraseIsRejected() {
        XCTAssertThrowsError(try SecureExportService.encrypt(Data("x".utf8), passphrase: "short")) { error in
            XCTAssertEqual(error as? ExportError, .weakPassphrase)
        }
        XCTAssertThrowsError(try SecureExportService.encrypt(Data("x".utf8), passphrase: "1234567")) { error in
            XCTAssertEqual(error as? ExportError, .weakPassphrase)
        }
        XCTAssertThrowsError(try SecureExportService.encrypt(Data("x".utf8), passphrase: "")) { error in
            XCTAssertEqual(error as? ExportError, .weakPassphrase)
        }
    }

    func testMinimumLengthPassphraseIsAccepted() throws {
        let encrypted = try SecureExportService.encrypt(Data("x".utf8), passphrase: "12345678")
        XCTAssertEqual(try SecureExportService.decrypt(encrypted, passphrase: "12345678"), Data("x".utf8))
    }

    func testEachEncryptionProducesDistinctCiphertext() throws {
        let plaintext = Data("same input".utf8)
        let first = try SecureExportService.encrypt(plaintext, passphrase: passphrase)
        let second = try SecureExportService.encrypt(plaintext, passphrase: passphrase)
        XCTAssertNotEqual(first, second)
        // Random salt per file.
        XCTAssertNotEqual(first.dropFirst(6).prefix(16), second.dropFirst(6).prefix(16))
        // Both still decrypt.
        XCTAssertEqual(try SecureExportService.decrypt(first, passphrase: passphrase), plaintext)
        XCTAssertEqual(try SecureExportService.decrypt(second, passphrase: passphrase), plaintext)
    }

    func testPrepareExportWritesPlainCSVOrEncryptedFile() throws {
        defer { SecureExportService.cleanUp() }

        let plainURL = try SecureExportService.prepareExport(csv: "a,b\r\n", passphrase: nil)
        XCTAssertEqual(plainURL.pathExtension, "csv")
        XCTAssertEqual(try Data(contentsOf: plainURL), Data("a,b\r\n".utf8))

        let emptyPassphraseURL = try SecureExportService.prepareExport(csv: "a,b\r\n", passphrase: "")
        XCTAssertEqual(emptyPassphraseURL.pathExtension, "csv")

        let encryptedURL = try SecureExportService.prepareExport(csv: "a,b\r\n", passphrase: passphrase)
        XCTAssertEqual(encryptedURL.pathExtension, "mtenc")
        let fileData = try Data(contentsOf: encryptedURL)
        XCTAssertEqual(try SecureExportService.decrypt(fileData, passphrase: passphrase), Data("a,b\r\n".utf8))

        XCTAssertThrowsError(try SecureExportService.prepareExport(csv: "a", passphrase: "short")) { error in
            XCTAssertEqual(error as? ExportError, .weakPassphrase)
        }
    }

    func testCleanUpRemovesExports() throws {
        let url = try SecureExportService.prepareExport(csv: "a\r\n", passphrase: nil)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        SecureExportService.cleanUp()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}

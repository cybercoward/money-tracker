import Foundation
import Observation
import SwiftData

enum ExportFormat: String, CaseIterable, Identifiable {
    case csv
    case pdf

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .csv: String(localized: "export.format.csv")
        case .pdf: String(localized: "export.format.pdf")
        }
    }
}

/// Export (share / email) and import, including optional passphrase encryption and PDF reports.
@MainActor
@Observable
final class DataExchangeViewModel {
    var format: ExportFormat = .csv {
        didSet {
            if format == .pdf { encryptExport = false }
            discardPreparedFile()
        }
    }
    var encryptExport = false {
        didSet { discardPreparedFile() }
    }
    var passphrase = ""
    var confirmPassphrase = ""
    var errorMessage: String?
    var importSummary: ImportSummary?
    /// Set when a chosen file is encrypted and needs a passphrase before it can be read.
    var pendingEncryptedData: Data?

    /// URL of the prepared file, ready for ShareLink or the mail composer.
    private(set) var preparedURL: URL?
    private(set) var preparedIsEncrypted = false
    private(set) var preparedMimeType = "text/csv"

    private let csv = CSVService()

    var passphraseIsValid: Bool {
        !encryptExport || (passphrase.count >= SecureExportService.minPassphraseLength
                           && passphrase == confirmPassphrase)
    }

    // MARK: Export

    /// Builds the export file (CSV, encrypted `.mtenc`, or PDF report).
    func prepareExport(
        transactions: [MoneyTransaction],
        accounts: [Account] = [],
        currencyCode: String = "IDR",
        ownerName: String = ""
    ) -> Bool {
        discardPreparedFile()
        do {
            switch format {
            case .csv:
                if encryptExport {
                    guard passphrase == confirmPassphrase else { throw SecurityFormError.passcodeMismatch }
                }
                let text = csv.export(transactions)
                preparedURL = try SecureExportService.prepareExport(
                    csv: text, passphrase: encryptExport ? passphrase : nil
                )
                preparedIsEncrypted = encryptExport
                preparedMimeType = encryptExport ? "application/octet-stream" : "text/csv"
            case .pdf:
                preparedURL = try PDFReportService.generateReport(
                    accounts: accounts,
                    transactions: transactions,
                    currencyCode: currencyCode,
                    periodTitle: String(localized: "pdf.report.allTransactions"),
                    ownerName: ownerName
                )
                preparedIsEncrypted = false
                preparedMimeType = "application/pdf"
            }
            errorMessage = nil
            return true
        } catch {
            errorMessage = ErrorMessage.text(for: error)
            return false
        }
    }

    /// Removes the prepared file and forgets the passphrase.
    func discardPreparedFile() {
        if let preparedURL { try? FileManager.default.removeItem(at: preparedURL) }
        preparedURL = nil
        preparedIsEncrypted = false
    }

    func finishExport() {
        discardPreparedFile()
        passphrase = ""
        confirmPassphrase = ""
    }

    // MARK: Import

    /// Reads a file chosen with the file importer. Size is checked before reading into memory.
    func importFile(at url: URL, in context: ModelContext) {
        errorMessage = nil
        importSummary = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= CSVService.maxBytes + 1_024 else { throw CSVError.fileTooLarge }
            let data = try Data(contentsOf: url)
            if SecureExportService.isEncrypted(data) {
                pendingEncryptedData = data
                return
            }
            try importData(data, in: context)
        } catch {
            errorMessage = ErrorMessage.text(for: error)
        }
    }

    /// Second step for encrypted files, after the user typed the passphrase.
    func importEncrypted(passphrase: String, in context: ModelContext) {
        guard let data = pendingEncryptedData else { return }
        do {
            let plain = try SecureExportService.decrypt(data, passphrase: passphrase)
            pendingEncryptedData = nil
            try importData(plain, in: context)
        } catch {
            errorMessage = ErrorMessage.text(for: error)
        }
    }

    func cancelEncryptedImport() {
        pendingEncryptedData = nil
    }

    private func importData(_ data: Data, in context: ModelContext) throws {
        let plan = try csv.parse(data)
        importSummary = try csv.commit(plan, into: context)
    }
}

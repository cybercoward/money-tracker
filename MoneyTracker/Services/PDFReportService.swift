import Foundation
import UIKit

/// Generates a clean, printable PDF financial report completely offline on-device.
///
/// Security notes:
/// - Rendered in memory via `UIGraphicsPDFRenderer` and written only to the protected
///   export temp directory (`NSFileProtectionComplete`), which is wiped after sharing/emailing,
///   on backgrounding, and on app lock.
/// - Zero network requests, zero third-party libraries.
enum PDFReportService {

    static func generateReport(
        accounts: [Account],
        transactions: [MoneyTransaction],
        currencyCode: String,
        periodTitle: String,
        ownerName: String = ""
    ) throws -> URL {
        let formatter = CurrencyFormatter(currencyCode: currencyCode)
        let pageRect = CGRect(x: 0, y: 0, width: 595.2, height: 841.8) // A4 at 72 DPI
        let margin: CGFloat = 40
        let contentWidth = pageRect.width - margin * 2

        let filtered = transactions
            .filter { $0.account?.currencyCode == currencyCode }
            .sorted { $0.date > $1.date }

        var totalIncome = Decimal.zero
        var totalExpense = Decimal.zero
        for tx in filtered where !tx.isTransfer {
            switch tx.type {
            case .income: totalIncome += tx.amount
            case .expense: totalExpense += tx.amount
            }
        }
        let totalBalance = BalanceService.totalBalance(of: accounts, currencyCode: currencyCode)

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .none

        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let pdfData = renderer.pdfData { ctx in
            var yOffset: CGFloat = 0

            func startNewPage() {
                ctx.beginPage()
                yOffset = margin
            }

            func ensureSpace(_ height: CGFloat) {
                if yOffset + height > pageRect.height - margin {
                    startNewPage()
                }
            }

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .bold),
                .foregroundColor: UIColor.black
            ]
            let subtitleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11, weight: .regular),
                .foregroundColor: UIColor.darkGray
            ]
            let sectionAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: UIColor.black
            ]
            let rowAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10, weight: .regular),
                .foregroundColor: UIColor.black
            ]
            let rowBoldAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: UIColor.black
            ]

            startNewPage()

            // Header
            let appTitle = String(localized: "pdf.report.title")
            appTitle.draw(in: CGRect(x: margin, y: yOffset, width: contentWidth, height: 26), withAttributes: titleAttrs)
            yOffset += 26

            let cleanOwner = InputValidator.sanitize(ownerName)
            let ownerSegment = cleanOwner.isEmpty ? "" : "\(String(localized: "pdf.report.preparedFor \(cleanOwner)")) • "
            let generatedLine = "\(ownerSegment)\(periodTitle) • \(currencyCode) • \(dateFormatter.string(from: Date()))"
            generatedLine.draw(in: CGRect(x: margin, y: yOffset, width: contentWidth, height: 16), withAttributes: subtitleAttrs)
            yOffset += 24

            // Summary Box
            let summaryRect = CGRect(x: margin, y: yOffset, width: contentWidth, height: 58)
            UIColor(white: 0.95, alpha: 1).setFill()
            UIBezierPath(roundedRect: summaryRect, cornerRadius: 8).fill()

            let colWidth = contentWidth / 3
            let labels = [
                (String(localized: "dashboard.totalBalance"), formatter.string(from: totalBalance)),
                (String(localized: "type.income"), formatter.string(from: totalIncome)),
                (String(localized: "type.expense"), formatter.string(from: totalExpense))
            ]
            for (idx, item) in labels.enumerated() {
                let x = margin + 12 + CGFloat(idx) * colWidth
                item.0.draw(in: CGRect(x: x, y: yOffset + 10, width: colWidth - 16, height: 14), withAttributes: subtitleAttrs)
                item.1.draw(in: CGRect(x: x, y: yOffset + 28, width: colWidth - 16, height: 18), withAttributes: sectionAttrs)
            }
            yOffset += 74

            // Accounts Section
            let activeAccounts = accounts.filter { !$0.isArchived && $0.currencyCode == currencyCode }
            if !activeAccounts.isEmpty {
                String(localized: "settings.accounts").draw(
                    in: CGRect(x: margin, y: yOffset, width: contentWidth, height: 18),
                    withAttributes: sectionAttrs
                )
                yOffset += 22
                for account in activeAccounts {
                    ensureSpace(18)
                    let nameText = "\(account.name) (\(account.type.displayName))"
                    let balText = formatter.string(from: BalanceService.balance(of: account))
                    nameText.draw(in: CGRect(x: margin, y: yOffset, width: contentWidth * 0.65, height: 15), withAttributes: rowAttrs)
                    balText.draw(in: CGRect(x: margin + contentWidth * 0.65, y: yOffset, width: contentWidth * 0.35, height: 15), withAttributes: rowBoldAttrs)
                    yOffset += 18
                }
                yOffset += 12
            }

            // Transactions Table (up to 500 most recent rows to keep PDF memory bounded)
            String(localized: "tab.transactions").draw(
                in: CGRect(x: margin, y: yOffset, width: contentWidth, height: 18),
                withAttributes: sectionAttrs
            )
            yOffset += 22

            for tx in filtered.prefix(500) {
                ensureSpace(20)
                let dateStr = dateFormatter.string(from: tx.date)
                let categoryStr = tx.isTransfer
                    ? String(localized: "transfer.label")
                    : (tx.category?.displayName ?? String(localized: "category.uncategorized"))
                let notePart = tx.note.isEmpty ? "" : " — \(tx.note)"
                let lineDesc = "\(dateStr)  |  \(categoryStr) (\(tx.account?.name ?? ""))\(notePart)"
                let amountStr = formatter.signedString(from: tx.signedAmount)

                lineDesc.draw(in: CGRect(x: margin, y: yOffset, width: contentWidth * 0.72, height: 15), withAttributes: rowAttrs)
                amountStr.draw(in: CGRect(x: margin + contentWidth * 0.74, y: yOffset, width: contentWidth * 0.26, height: 15), withAttributes: rowBoldAttrs)
                yOffset += 18
            }
        }

        return try SecureExportService.writeTemporaryFile(pdfData, baseName: "MoneyTracker-Report", fileExtension: "pdf")
    }
}

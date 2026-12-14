import SwiftUI
import SwiftData
import MessageUI

/// Wraps `MFMailComposeViewController` to attach an export file with zero financial figures in the body.
@MainActor
struct MailComposeView: UIViewControllerRepresentable {
    static var canSendMail: Bool {
        MFMailComposeViewController.canSendMail()
    }

    let fileURL: URL
    let mimeType: String
    let isEncrypted: Bool
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setSubject(String(localized: "export.email.subject"))

        // Privacy rule: never embed balances, totals, account names, or recipients in email metadata/body.
        let body = isEncrypted
            ? String(localized: "export.email.body.encrypted")
            : String(localized: "export.email.body.unencrypted")
        controller.setMessageBody(body, isHTML: false)

        do {
            let attachmentData = try Data(contentsOf: fileURL)
            controller.addAttachmentData(
                attachmentData,
                mimeType: mimeType,
                fileName: fileURL.lastPathComponent
            )
        } catch {
            AppLogger.logFailure(AppLogger.csv, "Reading mail export attachment", error: error)
        }

        return controller
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            if let error {
                AppLogger.logFailure(AppLogger.csv, "Mail composer completion", error: error)
            }
            onFinish()
        }
    }
}

#Preview {
    Group {
        if MailComposeView.canSendMail {
            Text("export.email.preview.ready")
        } else {
            ContentUnavailableView(
                "export.email.unavailable.title",
                systemImage: "envelope.badge.shield.half.filled",
                description: Text("export.email.unavailable.message")
            )
        }
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

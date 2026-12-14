import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import UIKit

/// Export (CSV, AES-256-GCM `.mtenc`, or PDF report via Email / Share) and all-or-nothing CSV/encrypted import.
@MainActor
struct ImportExportView: View {
    private enum PendingDestination {
        case email
        case share
    }

    private struct MailPayload: Identifiable {
        let id = UUID()
        let url: URL
        let mimeType: String
        let isEncrypted: Bool
    }

    private struct SharePayload: Identifiable {
        let id = UUID()
        let url: URL
    }

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var viewModel = DataExchangeViewModel()
    @State private var pendingUnencryptedDestination: PendingDestination?
    @State private var showMailUnavailableAlert = false
    @State private var activeMailPayload: MailPayload?
    @State private var activeSharePayload: SharePayload?
    @State private var showFileImporter = false
    @State private var decryptPassphrase = ""

    init() {}

    private var allowedImportContentTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .plainText, .data]
        if let mtencType = UTType(filenameExtension: SecureExportService.fileExtension) {
            types.insert(mtencType, at: 0)
        }
        return types
    }

    private var canTriggerExport: Bool {
        !transactions.isEmpty && viewModel.passphraseIsValid
    }

    private var isDecryptPromptPresented: Binding<Bool> {
        Binding(
            get: { viewModel.pendingEncryptedData != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.cancelEncryptedImport()
                    decryptPassphrase = ""
                }
            }
        )
    }

    var body: some View {
        List {
            if let errorMessage = viewModel.errorMessage, viewModel.pendingEncryptedData == nil {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                        Spacer()
                        Button {
                            viewModel.errorMessage = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("action.dismiss"))
                    }
                }
            }

            exportFormatSection
            exportActionsSection
            importSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("settings.importexport")
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                viewModel.passphrase = ""
                viewModel.confirmPassphrase = ""
                decryptPassphrase = ""
            }
        }
        .onDisappear {
            viewModel.finishExport()
        }
        .confirmationDialog(
            unencryptedDialogTitle,
            isPresented: Binding(
                get: { pendingUnencryptedDestination != nil },
                set: { if !$0 { pendingUnencryptedDestination = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(unencryptedConfirmButtonKey, role: .destructive) {
                let destination = pendingUnencryptedDestination
                pendingUnencryptedDestination = nil
                if let destination {
                    executeExport(for: destination)
                }
            }
            Button("action.cancel", role: .cancel) {
                pendingUnencryptedDestination = nil
            }
        } message: {
            Text(unencryptedDialogMessage)
        }
        .alert("export.email.unavailable.title", isPresented: $showMailUnavailableAlert) {
            Button("action.ok", role: .cancel) {}
        } message: {
            Text("export.email.unavailable.message")
        }
        .sheet(
            item: $activeMailPayload,
            onDismiss: {
                viewModel.finishExport()
            }
        ) { payload in
            MailComposeView(
                fileURL: payload.url,
                mimeType: payload.mimeType,
                isEncrypted: payload.isEncrypted
            ) {
                activeMailPayload = nil
                viewModel.finishExport()
            }
            .ignoresSafeArea()
        }
        .sheet(
            item: $activeSharePayload,
            onDismiss: {
                viewModel.finishExport()
            }
        ) { payload in
            ShareSheetView(fileURL: payload.url) {
                activeSharePayload = nil
                viewModel.finishExport()
            }
            .ignoresSafeArea()
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: allowedImportContentTypes,
            allowsMultipleSelection: false
        ) { result in
            handleFileImportResult(result)
        }
        .sheet(isPresented: isDecryptPromptPresented) {
            encryptedImportPassphraseSheet
        }
    }

    // MARK: - Sections

    private var exportFormatSection: some View {
        Section {
            Picker("export.format.label", selection: $viewModel.format) {
                ForEach(ExportFormat.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: viewModel.format) { _, _ in
                Haptics.selection()
            }

            LabeledContent("export.records.count", value: "\(transactions.count)")

            if viewModel.format == .csv {
                Toggle("export.encrypt.toggle", isOn: $viewModel.encryptExport)
                    .onChange(of: viewModel.encryptExport) { _, _ in
                        Haptics.selection()
                    }

                if viewModel.encryptExport {
                    SecureField("export.encrypt.passphrase.placeholder", text: $viewModel.passphrase)
                        .textContentType(.newPassword)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    SecureField("export.encrypt.confirm.placeholder", text: $viewModel.confirmPassphrase)
                        .textContentType(.newPassword)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    HStack(spacing: 6) {
                        Image(
                            systemName: viewModel.passphraseIsValid
                                ? "checkmark.circle.fill"
                                : "info.circle"
                        )
                        .foregroundStyle(viewModel.passphraseIsValid ? Color.green : Color.secondary)

                        Text("export.encrypt.minlength.hint \(SecureExportService.minPassphraseLength)")
                            .font(.caption)
                            .foregroundStyle(passphraseHintColor)
                    }
                }
            }
        } header: {
            Text("export.section.configuration")
        } footer: {
            Text(
                viewModel.format == .csv
                    ? LocalizedStringKey("export.section.csv.footnote")
                    : LocalizedStringKey("export.section.pdf.footnote")
            )
        }
    }

    private var exportActionsSection: some View {
        Section {
            Button {
                handleExportTap(destination: .email)
            } label: {
                Label("export.action.email", systemImage: "envelope.fill")
            }
            .disabled(!canTriggerExport)

            Button {
                handleExportTap(destination: .share)
            } label: {
                Label("export.action.share", systemImage: "square.and.arrow.up")
            }
            .disabled(!canTriggerExport)
        } header: {
            Text("export.section.actions")
        } footer: {
            if transactions.isEmpty {
                Text("export.empty.footnote")
            } else {
                Text("export.cleanup.footnote")
            }
        }
    }

    private var importSection: some View {
        Section {
            Button {
                viewModel.errorMessage = nil
                showFileImporter = true
            } label: {
                Label("import.action.choosefile", systemImage: "square.and.arrow.down")
            }

            if let summary = viewModel.importSummary {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("import.summary.title")
                            .font(.subheadline.weight(.semibold))
                        Text("import.summary.imported \(summary.imported)")
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Text("import.summary.skipped \(summary.skippedDuplicates)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("import.section.title")
        } footer: {
            Text("import.section.footnote")
        }
    }

    private var encryptedImportPassphraseSheet: some View {
        NavigationStack {
            Form {
                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    SecureField("import.decrypt.passphrase.placeholder", text: $decryptPassphrase)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("import.decrypt.header")
                } footer: {
                    Text("import.decrypt.footnote")
                }

                Section {
                    Button {
                        submitEncryptedImport()
                    } label: {
                        Text("import.decrypt.submit")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(decryptPassphrase.isEmpty)
                }
            }
            .navigationTitle("import.decrypt.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        viewModel.cancelEncryptedImport()
                        viewModel.errorMessage = nil
                        decryptPassphrase = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("import.decrypt.action") {
                        submitEncryptedImport()
                    }
                    .fontWeight(.semibold)
                    .disabled(decryptPassphrase.isEmpty)
                }
            }
        }
    }

    // MARK: - Helpers

    private var passphraseHintColor: Color {
        if !viewModel.passphrase.isEmpty && !viewModel.confirmPassphrase.isEmpty && !viewModel.passphraseIsValid {
            return .orange
        }
        return .secondary
    }

    private var unencryptedDialogTitle: LocalizedStringKey {
        switch pendingUnencryptedDestination {
        case .email:
            "export.unencrypted.email.title"
        case .share, .none:
            "export.unencrypted.share.title"
        }
    }

    private var unencryptedDialogMessage: LocalizedStringKey {
        switch pendingUnencryptedDestination {
        case .email:
            "export.unencrypted.email.message"
        case .share, .none:
            "export.unencrypted.share.message"
        }
    }

    private var unencryptedConfirmButtonKey: LocalizedStringKey {
        switch pendingUnencryptedDestination {
        case .email:
            "export.unencrypted.sendanyway"
        case .share, .none:
            "export.unencrypted.exportanyway"
        }
    }

    private func handleExportTap(destination: PendingDestination) {
        viewModel.errorMessage = nil
        if !viewModel.encryptExport {
            pendingUnencryptedDestination = destination
        } else {
            executeExport(for: destination)
        }
    }

    private func executeExport(for destination: PendingDestination) {
        if destination == .email && !MailComposeView.canSendMail {
            Haptics.warning()
            showMailUnavailableAlert = true
            return
        }

        guard viewModel.prepareExport(
            transactions: transactions,
            accounts: accounts,
            currencyCode: environment.settings.currencyCode,
            ownerName: environment.settings.ownerName
        ), let url = viewModel.preparedURL else {
            Haptics.error()
            return
        }

        Haptics.selection()
        switch destination {
        case .email:
            activeMailPayload = MailPayload(
                url: url,
                mimeType: viewModel.preparedMimeType,
                isEncrypted: viewModel.preparedIsEncrypted
            )
        case .share:
            activeSharePayload = SharePayload(url: url)
        }
    }

    private func handleFileImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            viewModel.importFile(at: url, in: context)
            if viewModel.importSummary != nil {
                Haptics.success()
                Task {
                    await environment.afterDataChange(context: context)
                }
            } else if viewModel.pendingEncryptedData != nil {
                decryptPassphrase = ""
                Haptics.selection()
            } else if viewModel.errorMessage != nil {
                Haptics.error()
            }
        case .failure(let error):
            viewModel.errorMessage = ErrorMessage.text(for: error)
            Haptics.error()
        }
    }

    private func submitEncryptedImport() {
        viewModel.importEncrypted(passphrase: decryptPassphrase, in: context)
        if viewModel.importSummary != nil {
            decryptPassphrase = ""
            Haptics.success()
            Task {
                await environment.afterDataChange(context: context)
            }
        } else {
            Haptics.error()
        }
    }
}

// MARK: - Share Sheet Wrapper

@MainActor
private struct ShareSheetView: UIViewControllerRepresentable {
    let fileURL: URL
    let onComplete: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: [fileURL],
            applicationActivities: nil
        )
        controller.completionWithItemsHandler = { _, _, _, _ in
            onComplete()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#Preview {
    NavigationStack {
        ImportExportView()
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

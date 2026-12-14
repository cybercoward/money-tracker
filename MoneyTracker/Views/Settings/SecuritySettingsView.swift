import SwiftUI
import SwiftData
import LocalAuthentication

/// App lock configuration, biometric unlock, auto-lock timing, live security audit, and emergency wipe.
@MainActor
struct SecuritySettingsView: View {
    private enum ActiveSheet: Identifiable {
        case setupPasscode
        case changePasscode
        case disablePasscode
        case verifyBeforeWipe

        var id: Self { self }
    }

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var context

    @State private var viewModel: SecuritySettingsViewModel?
    @State private var activeSheet: ActiveSheet?
    @State private var wipePasscodeVerified = false
    @State private var showWipeConfirmation = false
    @State private var showWipeCompletedAlert = false

    private var isLockConfigured: Bool {
        environment.settings.isLockEnabled && environment.settings.hasPasscode
    }

    private var auditItems: [SecurityCheckItem] {
        SecurityAuditService.evaluate(auth: environment.auth, settings: environment.settings)
    }

    var body: some View {
        @Bindable var settings = environment.settings
        let vm = resolvedViewModel()

        List {
            if let errorMessage = vm.errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            }

            securityAuditSection
            appLockSection(settings: settings, viewModel: vm)
            privacyBlurSection(settings: settings)
            emergencyWipeSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("settings.security")
        .onAppear {
            if viewModel == nil {
                viewModel = SecuritySettingsViewModel(auth: environment.auth)
            }
        }
        .sheet(
            item: $activeSheet,
            onDismiss: {
                if wipePasscodeVerified {
                    wipePasscodeVerified = false
                    showWipeConfirmation = true
                }
            }
        ) { sheet in
            switch sheet {
            case .setupPasscode:
                SetupPasscodeSheet(viewModel: resolvedViewModel())
            case .changePasscode:
                ChangePasscodeSheet(viewModel: resolvedViewModel())
            case .disablePasscode:
                VerifyPasscodeSheet(
                    titleKey: "security.disable.title",
                    messageKey: "security.disable.message",
                    confirmKey: "security.disable.confirm",
                    isDestructive: true
                ) { currentPasscode in
                    resolvedViewModel().disableLock(current: currentPasscode)
                }
            case .verifyBeforeWipe:
                VerifyPasscodeSheet(
                    titleKey: "security.wipe.verify.title",
                    messageKey: "security.wipe.verify.message",
                    confirmKey: "security.wipe.verify.continue",
                    isDestructive: true
                ) { currentPasscode in
                    if environment.auth.confirmPasscode(currentPasscode) {
                        resolvedViewModel().errorMessage = nil
                        wipePasscodeVerified = true
                        return true
                    } else {
                        resolvedViewModel().errorMessage = SecurityFormError.wrongPasscode.errorDescription
                        return false
                    }
                }
            }
        }
        .confirmationDialog(
            "security.wipe.confirm.title",
            isPresented: $showWipeConfirmation,
            titleVisibility: .visible
        ) {
            Button("security.wipe.confirm.action", role: .destructive) {
                performEmergencyWipe()
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("security.wipe.confirm.message")
        }
        .alert("security.wipe.done.title", isPresented: $showWipeCompletedAlert) {
            Button("action.ok", role: .cancel) {}
        } message: {
            Text("security.wipe.done.message")
        }
    }

    // MARK: - Sections

    private var securityAuditSection: some View {
        Section {
            ForEach(auditItems) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: auditSymbol(for: item.level))
                        .font(.title3)
                        .foregroundStyle(auditColor(for: item.level))
                        .frame(width: 26)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(LocalizedStringKey(item.titleKey))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        Text(LocalizedStringKey(item.detailKey))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 3)
            }
        } header: {
            Text("security.section.audit")
        } footer: {
            Text("security.section.audit.footnote")
        }
    }

    private func appLockSection(settings: SettingsStore, viewModel: SecuritySettingsViewModel) -> some View {
        @Bindable var bindableSettings = settings

        return Section {
            if isLockConfigured {
                Button {
                    viewModel.errorMessage = nil
                    activeSheet = .changePasscode
                } label: {
                    Label("security.action.changepasscode", systemImage: "key.fill")
                }

                Button(role: .destructive) {
                    viewModel.errorMessage = nil
                    activeSheet = .disablePasscode
                } label: {
                    Label("security.action.disablelock", systemImage: "lock.open.fill")
                }

                Button {
                    Haptics.tap()
                    environment.auth.lock()
                } label: {
                    Label("security.action.locknow", systemImage: "lock.fill")
                }
            } else {
                Button {
                    viewModel.errorMessage = nil
                    activeSheet = .setupPasscode
                } label: {
                    Label("security.action.enablelock", systemImage: "lock.badge.clock.fill")
                        .fontWeight(.medium)
                }
            }

            if environment.auth.isBiometryAvailable {
                Toggle(
                    isOn: Binding(
                        get: { environment.settings.isBiometricsEnabled },
                        set: { enabled in
                            Task {
                                await viewModel.setBiometrics(enabled)
                                Haptics.selection()
                            }
                        }
                    )
                ) {
                    Label(biometricTitleKey, systemImage: biometricSymbolName)
                }
                .disabled(!isLockConfigured)
            }

            Picker("security.autolock.title", selection: $bindableSettings.autoLockSeconds) {
                ForEach(SettingsStore.autoLockOptions, id: \.self) { seconds in
                    Text(autoLockLabel(for: seconds))
                        .tag(seconds)
                }
            }
            .disabled(!isLockConfigured)
            .onChange(of: environment.settings.autoLockSeconds) { _, _ in
                Haptics.selection()
            }
        } header: {
            Text("security.section.applock")
        } footer: {
            Text("security.section.applock.footnote")
        }
    }

    private func privacyBlurSection(settings: SettingsStore) -> some View {
        @Bindable var bindableSettings = settings

        return Section {
            Toggle(isOn: $bindableSettings.blockScreenCapture) {
                Label("security.screencapture.toggle", systemImage: "rectangle.inset.filled.and.person.filled")
            }
            .onChange(of: environment.settings.blockScreenCapture) { _, _ in
                Haptics.selection()
            }

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "eye.slash.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("security.privacyblur.title")
                        .font(.subheadline.weight(.semibold))
                    Text("security.privacyblur.description")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("security.section.privacyblur")
        } footer: {
            Text("security.screencapture.footnote")
        }
    }

    private var emergencyWipeSection: some View {
        Section {
            Button(role: .destructive) {
                resolvedViewModel().errorMessage = nil
                if isLockConfigured {
                    wipePasscodeVerified = false
                    activeSheet = .verifyBeforeWipe
                } else {
                    showWipeConfirmation = true
                }
            } label: {
                Label("security.wipe.button", systemImage: "trash.fill")
                    .fontWeight(.semibold)
            }
        } header: {
            Text("security.section.wipe")
        } footer: {
            Text("security.section.wipe.footnote")
        }
    }

    // MARK: - Helpers

    private func resolvedViewModel() -> SecuritySettingsViewModel {
        if let viewModel {
            return viewModel
        }
        return SecuritySettingsViewModel(auth: environment.auth)
    }

    private func performEmergencyWipe() {
        let vm = resolvedViewModel()
        if viewModel == nil { viewModel = vm }
        do {
            try SecurityAuditService.wipeAllFinancialData(
                in: context,
                currencyCode: environment.settings.currencyCode,
                notifications: environment.notifications
            )
            vm.errorMessage = nil
            Haptics.success()
            showWipeCompletedAlert = true
        } catch {
            vm.errorMessage = ErrorMessage.text(for: error)
            Haptics.error()
        }
    }

    private func auditSymbol(for level: SecurityCheckItem.Level) -> String {
        switch level {
        case .secure: "checkmark.seal.fill"
        case .advisory: "exclamationmark.shield.fill"
        case .warning: "xmark.shield.fill"
        }
    }

    private func auditColor(for level: SecurityCheckItem.Level) -> Color {
        switch level {
        case .secure: .green
        case .advisory: .orange
        case .warning: .red
        }
    }

    private var biometricTitleKey: LocalizedStringKey {
        switch environment.auth.biometryType {
        case .faceID: "security.biometrics.faceid"
        case .touchID: "security.biometrics.touchid"
        case .opticID: "security.biometrics.opticid"
        default: "security.biometrics.generic"
        }
    }

    private var biometricSymbolName: String {
        switch environment.auth.biometryType {
        case .faceID: "faceid"
        case .opticID: "opticid"
        default: "touchid"
        }
    }

    private func autoLockLabel(for seconds: Int) -> LocalizedStringKey {
        switch seconds {
        case 0: "security.autolock.immediately"
        case 30: "security.autolock.30s"
        case 60: "security.autolock.1m"
        case 300: "security.autolock.5m"
        default: "security.autolock.seconds \(seconds)"
        }
    }
}

// MARK: - Passcode Sheets

private func clampNumericPasscode(_ input: String) -> String {
    let digits = input.filter { $0.isASCII && $0.isNumber }
    return String(digits.prefix(InputValidator.passcodeLength))
}

@MainActor
private struct SetupPasscodeSheet: View {
    @Bindable var viewModel: SecuritySettingsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var passcode = ""
    @State private var confirmPasscode = ""

    private var canSubmit: Bool {
        passcode.count == InputValidator.passcodeLength
            && confirmPasscode.count == InputValidator.passcodeLength
    }

    var body: some View {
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
                    SecureField("security.passcode.new.placeholder", text: $passcode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: passcode) { _, value in
                            let clamped = clampNumericPasscode(value)
                            if clamped != value { passcode = clamped }
                        }

                    SecureField("security.passcode.confirm.placeholder", text: $confirmPasscode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: confirmPasscode) { _, value in
                            let clamped = clampNumericPasscode(value)
                            if clamped != value { confirmPasscode = clamped }
                        }
                } header: {
                    Text("security.setup.header")
                } footer: {
                    Text("security.setup.footnote")
                }

                Section {
                    Button {
                        submit()
                    } label: {
                        Text("security.setup.submit")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!canSubmit)
                }
            }
            .navigationTitle("security.setup.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        viewModel.errorMessage = nil
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        submit()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSubmit)
                }
            }
        }
    }

    private func submit() {
        if viewModel.setUpPasscode(passcode, confirm: confirmPasscode) {
            Haptics.success()
            dismiss()
        } else {
            Haptics.error()
        }
    }
}

@MainActor
private struct ChangePasscodeSheet: View {
    @Bindable var viewModel: SecuritySettingsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var currentPasscode = ""
    @State private var newPasscode = ""
    @State private var confirmPasscode = ""

    private var canSubmit: Bool {
        currentPasscode.count == InputValidator.passcodeLength
            && newPasscode.count == InputValidator.passcodeLength
            && confirmPasscode.count == InputValidator.passcodeLength
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }

                Section("security.change.section.current") {
                    SecureField("security.passcode.current.placeholder", text: $currentPasscode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: currentPasscode) { _, value in
                            let clamped = clampNumericPasscode(value)
                            if clamped != value { currentPasscode = clamped }
                        }
                }

                Section {
                    SecureField("security.passcode.new.placeholder", text: $newPasscode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: newPasscode) { _, value in
                            let clamped = clampNumericPasscode(value)
                            if clamped != value { newPasscode = clamped }
                        }

                    SecureField("security.passcode.confirm.placeholder", text: $confirmPasscode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: confirmPasscode) { _, value in
                            let clamped = clampNumericPasscode(value)
                            if clamped != value { confirmPasscode = clamped }
                        }
                } header: {
                    Text("security.change.section.new")
                } footer: {
                    Text("security.setup.footnote")
                }

                Section {
                    Button {
                        submit()
                    } label: {
                        Text("security.change.submit")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!canSubmit)
                }
            }
            .navigationTitle("security.change.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        viewModel.errorMessage = nil
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        submit()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSubmit)
                }
            }
        }
    }

    private func submit() {
        if viewModel.changePasscode(current: currentPasscode, new: newPasscode, confirm: confirmPasscode) {
            Haptics.success()
            dismiss()
        } else {
            Haptics.error()
        }
    }
}

@MainActor
private struct VerifyPasscodeSheet: View {
    let titleKey: LocalizedStringKey
    let messageKey: LocalizedStringKey
    let confirmKey: LocalizedStringKey
    let isDestructive: Bool
    let onVerify: (String) -> Bool

    @Environment(\.dismiss) private var dismiss

    @State private var passcode = ""
    @State private var localError: String?

    private var canSubmit: Bool {
        passcode.count == InputValidator.passcodeLength
    }

    var body: some View {
        NavigationStack {
            Form {
                if let localError {
                    Section {
                        Label(localError, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    SecureField("security.passcode.current.placeholder", text: $passcode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: passcode) { _, value in
                            let clamped = clampNumericPasscode(value)
                            if clamped != value { passcode = clamped }
                        }
                } footer: {
                    Text(messageKey)
                }

                Section {
                    Button(role: isDestructive ? .destructive : nil) {
                        submit()
                    } label: {
                        Text(confirmKey)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!canSubmit)
                }
            }
            .navigationTitle(titleKey)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func submit() {
        if onVerify(passcode) {
            localError = nil
            Haptics.success()
            dismiss()
        } else {
            passcode = ""
            localError = SecurityFormError.wrongPasscode.errorDescription
            Haptics.error()
        }
    }
}

#Preview {
    NavigationStack {
        SecuritySettingsView()
    }
    .environment(AppEnvironment(settings: SettingsStore(store: InMemorySecureStore())))
    .modelContainer(SampleData.container)
}

import SwiftUI
import UniformTypeIdentifiers

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    let env: AppEnvironment
    @State private var vm: SettingsViewModel
    @State private var lockBusy = false
    @State private var remindersOn = false

    @State private var askExportPass = false
    @State private var exportPass = ""
    @State private var exportDoc: BackupDocument?
    @State private var showExporter = false

    @State private var showImporter = false
    @State private var importedData: Data?
    @State private var askImportPass = false
    @State private var importPass = ""
    @State private var confirmErase = false

    init(env: AppEnvironment) {
        self.env = env
        _vm = State(initialValue: SettingsViewModel(store: env.store))
    }

    private var currencies: [String] { CurrencyOptions.list(including: vm.currencyCode) }

    var body: some View {
        Form {
            Section("General") {
                Picker("Currency", selection: $vm.currencyCode) {
                    ForEach(currencies, id: \.self) { Text("\($0) – \(Locale.current.localizedString(forCurrencyCode: $0) ?? $0)").tag($0) }
                }
            }
            Section {
                Toggle(isOn: Binding(get: { env.lock.isEnabled }, set: { newValue in
                    Task { lockBusy = true; await env.lock.setEnabled(newValue); lockBusy = false }
                })) {
                    Label("Require \(env.lock.biometryName)", systemImage: "faceid")
                }
                .disabled(lockBusy)
                .accessibilityIdentifier("appLockToggle")
                if let err = env.lock.lastError { Text(err).font(.footnote).foregroundStyle(.red) }
            } header: { Text("Security") } footer: {
                Text("Montra locks when it goes to the background. Falls back to your device passcode. The lock setting is stored in the Keychain.")
            }
            Section {
                Button { Task { remindersOn = await ReminderService().center.requestAuthorization(); await env.refreshReminders() } } label: {
                    Label(remindersOn ? "Reminders enabled" : "Enable Reminders", systemImage: "bell.badge")
                }
                .accessibilityIdentifier("enableRemindersButton")
            } header: { Text("Reminders") } footer: {
                Text("Local notifications for subscriptions, EMIs, card due dates and recurring bills. They are scheduled on this device only.")
            }
            Section {
                Button { askExportPass = true } label: { Label("Create Encrypted Backup", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("createBackupButton")
                Button { showImporter = true } label: { Label("Restore from Backup", systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("restoreBackupButton")
                if let d = vm.lastBackup {
                    Text("Last backup: \(d.formatted(date: .abbreviated, time: .shortened))").font(.footnote).foregroundStyle(.secondary)
                }
            } header: { Text("Backup & Restore") } footer: {
                Text("Backups are encrypted with your passphrase (AES-256-GCM) and saved wherever you choose. Montra cannot recover a lost passphrase. Restoring replaces all current data.")
            }
            Section("Data Integrity") {
                Button { vm.runIntegrityCheck() } label: { Label("Run Integrity Check", systemImage: "checkmark.shield") }
                if vm.integrityChecked {
                    if vm.issues.isEmpty {
                        Label("No problems found", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        ForEach(vm.issues) { Text($0.message).font(.footnote) }
                        if vm.issues.contains(where: \.isRepairable) {
                            Button("Repair Fixable Issues") { vm.repair() }
                        }
                    }
                }
            }
            Section {
                Button("Erase All Data", role: .destructive) { confirmErase = true }
            } footer: { Text("Montra stores everything on this device only. Nothing is sent to any server.") }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                LabeledContent("Storage", value: "On-device only")
            }
        }
        .navigationTitle("Settings")
        .task { vm.reload(); remindersOn = await ReminderService().center.authorizationGranted() }
        .errorAlert($vm.errorMessage)
        .alert("Backup", isPresented: Binding(get: { vm.message != nil }, set: { if !$0 { vm.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(vm.message ?? "") }
        .alert("Backup Passphrase", isPresented: $askExportPass) {
            SecureField("At least 8 characters", text: $exportPass)
            Button("Cancel", role: .cancel) { exportPass = "" }
            Button("Create") {
                exportDoc = vm.makeBackup(passphrase: exportPass)
                exportPass = ""
                showExporter = exportDoc != nil
            }
        } message: { Text("You'll need this passphrase to restore the backup.") }
        .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .data,
                      defaultFilename: "Montra-\(Date().formatted(.iso8601.year().month().day())).montrabackup") { result in
            if case .failure(let e) = result { vm.errorMessage = e.localizedDescription }
            exportDoc = nil
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do { importedData = try Data(contentsOf: url); askImportPass = true }
                catch { vm.errorMessage = error.localizedDescription }
            case .failure(let e): vm.errorMessage = e.localizedDescription
            }
        }
        .alert("Backup Passphrase", isPresented: $askImportPass) {
            SecureField("Passphrase", text: $importPass)
            Button("Cancel", role: .cancel) { importPass = ""; importedData = nil }
            Button("Restore", role: .destructive) {
                if let data = importedData { vm.restore(from: data, passphrase: importPass) }
                importPass = ""; importedData = nil
            }
        } message: { Text("This replaces ALL current accounts, transactions, categories and budgets.") }
        .confirmationDialog("Erase all data?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase Everything", role: .destructive) { vm.eraseAll(); env.refreshOnboarding() }
        } message: { Text("This cannot be undone. Create a backup first if unsure.") }
    }
}

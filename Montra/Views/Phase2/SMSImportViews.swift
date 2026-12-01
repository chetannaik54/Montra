import SwiftUI

struct SMSImportView: View {
    let env: AppEnvironment
    @State private var vm: SMSImportViewModel
    @State private var reviewing: SMSImport?
    @FocusState private var pasteFocused: Bool
    @Environment(\.openURL) private var openURL

    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: SMSImportViewModel(store: env.store)) }

    var body: some View {
        List {
            Section {
                Toggle("Save confident messages automatically", isOn: $vm.autoImport).accessibilityIdentifier("autoImportToggle")
                LabeledContent("Imported so far", value: "\(vm.importedCount)")
            } footer: {
                Text("A message is saved automatically only when it matches an account by its last digits and doesn't look like a duplicate. Everything else waits below for your OK.")
            }

            if !vm.pending.isEmpty {
                Section("Needs review (\(vm.pending.count))") {
                    ForEach(vm.pending) { item in
                        Button { reviewing = item } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(item.merchant.isEmpty ? (item.kind == .income ? "Money received" : "Payment") : item.merchant)
                                    Spacer()
                                    MoneyText(amount: item.amount, currencyCode: vm.currencyCode).foregroundStyle(item.kind == .income ? .green : .primary)
                                }
                                Text(item.reason.prefix(1).uppercased() + item.reason.dropFirst()).font(.caption).foregroundStyle(.orange)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .buttonStyle(.plain)
                        .swipeActions { Button(role: .destructive) { vm.dismiss(item) } label: { Label("Dismiss", systemImage: "xmark") } }
                    }
                }
            }

            Section {
                TextField("Paste a bank SMS here", text: $vm.pasteText, axis: .vertical)
                    .lineLimit(3...6).focused($pasteFocused).accessibilityIdentifier("smsPasteField")
                HStack {
                    PasteButton(payloadType: String.self) { strings in
                        if let s = strings.first { vm.pasteText = s }
                    }
                    Spacer()
                    Button("Import") { pasteFocused = false; vm.importPasted() }
                        .buttonStyle(.borderedProminent)
                        .disabled(vm.pasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("smsImportButton")
                }
                if let o = vm.lastOutcome { Text(o).font(.footnote).accessibilityIdentifier("smsOutcome") }
            } header: { Text("Import a message manually") }

            Section {
                step("1", "Open the Shortcuts app → Automation → New Automation → Message.")
                step("2", "Under Sender or Message Contains, add your bank's sender ID (for example HDFCBK) or the word “debited”. Choose Run Immediately.")
                step("3", "Add the action “Import Bank SMS” from Montra and set Message to the Shortcut Input (the message text).")
                step("4", "In each Montra account, enter the last 3–4 digits of its bank account or card so alerts can be matched.")
                Button { if let u = URL(string: "shortcuts://") { openURL(u) } } label: { Label("Open Shortcuts", systemImage: "arrow.up.forward.app") }
            } header: { Text("Set up automatic import") } footer: {
                Text("iOS does not let any app read your messages directly. This automation hands each bank SMS to Montra on your iPhone; nothing is uploaded. If the phone is locked when a message arrives, it is held safely and imported when you next open Montra.")
            }
        }
        .navigationTitle("SMS Import")
        .sheet(item: $reviewing) { SMSReviewView(env: env, vm: vm, item: $0) }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }

    private func step(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n).font(.caption.bold()).frame(width: 22, height: 22).background(Color.accentColor.opacity(0.2), in: Circle()).accessibilityHidden(true)
            Text(text).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(n). \(text)")
    }
}

struct SMSReviewView: View {
    let env: AppEnvironment
    let vm: SMSImportViewModel
    let item: SMSImport
    @Environment(\.dismiss) private var dismiss
    @State private var accountID: UUID?
    @State private var categoryID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section("Message") {
                    LabeledContent("Type", value: item.kind.title)
                    LabeledContent("Amount") { MoneyText(amount: item.amount, currencyCode: vm.currencyCode) }
                    LabeledContent("Date", value: item.date.formatted(date: .abbreviated, time: .omitted))
                    if !item.merchant.isEmpty { LabeledContent("Payee", value: item.merchant) }
                    if !item.accountHint.isEmpty { LabeledContent("Account ending", value: item.accountHint) }
                    Text(item.rawText).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Section("Save as") {
                    Picker("Account", selection: $accountID) {
                        Text("Choose…").tag(UUID?.none)
                        ForEach(vm.accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }.accessibilityIdentifier("reviewAccountPicker")
                    Picker("Category", selection: $categoryID) {
                        Text("Uncategorized").tag(UUID?.none)
                        ForEach(vm.categories(for: item.kind)) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                }
                Section {
                    Button("Dismiss This Message", role: .destructive) { vm.dismiss(item); dismiss() }
                }
            }
            .navigationTitle("Review").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if vm.approve(item, accountID: accountID, categoryID: categoryID, subcategoryID: item.suggestedCategoryID == categoryID ? item.suggestedSubcategoryID : nil) { dismiss() }
                    }.accessibilityIdentifier("reviewSave")
                }
            }
            .onAppear {
                accountID = item.suggestedAccountID ?? (vm.accounts.count == 1 ? vm.accounts.first?.id : nil)
                categoryID = item.suggestedCategoryID
            }
        }
    }
}

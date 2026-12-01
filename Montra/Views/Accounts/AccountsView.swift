import SwiftUI

struct AccountsView: View {
    let env: AppEnvironment
    @State private var vm: AccountsViewModel
    @State private var editing: Account?
    @State private var showAdd = false
    @State private var pendingDelete: Account?

    init(env: AppEnvironment) {
        self.env = env
        _vm = State(initialValue: AccountsViewModel(store: env.store))
    }

    var body: some View {
        List {
            if vm.rows.isEmpty {
                ContentUnavailableView("No Accounts", systemImage: "creditcard", description: Text("Tap + to add one."))
            }
            ForEach(vm.rows) { row in
                Button { editing = row.account } label: { AccountRowView(row: row, currencyCode: vm.currencyCode) }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { pendingDelete = row.account } label: { Label("Delete", systemImage: "trash") }
                        Button { vm.toggleArchive(row.account) } label: {
                            Label(row.account.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox")
                        }.tint(.gray)
                    }
            }
            if !vm.rows.isEmpty {
                Section {
                    HStack { Text("Total"); Spacer(); MoneyText(amount: vm.total, currencyCode: vm.currencyCode).bold() }
                        .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle("Accounts")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showAdd = true } label: { Label("Add Account", systemImage: "plus") }
                    .accessibilityIdentifier("addAccountButton")
            }
        }
        .sheet(isPresented: $showAdd) { AccountFormView(env: env) }
        .sheet(item: $editing) { AccountFormView(env: env, editing: $0) }
        .confirmationDialog("Delete this account?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Delete Account and Its Transactions", role: .destructive) {
                if let a = pendingDelete { vm.delete(a) }
                pendingDelete = nil
            }
        } message: {
            Text("All transactions in this account, and transfers into it, will be permanently deleted.")
        }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct AccountFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: AccountFormViewModel

    init(env: AppEnvironment, editing: Account? = nil) {
        self.env = env
        _vm = State(initialValue: AccountFormViewModel(store: env.store, editing: editing))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $vm.name).accessibilityIdentifier("accountNameField")
                    Picker("Type", selection: $vm.type) {
                        ForEach(AccountType.allCases) { Text($0.title).tag($0) }
                    }
                    HStack {
                        Text(vm.editing == nil ? "Opening balance" : "Opening balance")
                        TextField("0.00", text: $vm.balanceText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("accountBalanceField")
                    }
                    Toggle("Include in net balance", isOn: $vm.includeInNetWorth)
                    HStack {
                        Text("Last digits")
                        TextField("e.g. 1234 (for SMS import)", text: $vm.last4)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("accountLast4Field")
                    }
                } footer: {
                    Text("Currency: \(vm.currencyCode). Balances are calculated from the opening balance plus all transactions.")
                }
                Section("Color") { SwatchPicker(selection: $vm.colorHex) }
            }
            .navigationTitle(vm.editing == nil ? "New Account" : "Edit Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveAccountButton")
                }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

import SwiftUI

struct TransactionsView: View {
    let env: AppEnvironment
    @State private var vm: TransactionsViewModel
    @State private var showAdd = false
    @State private var showQuickAdd = false
    @State private var editing: Transaction?

    init(env: AppEnvironment) {
        self.env = env
        _vm = State(initialValue: TransactionsViewModel(store: env.store))
    }

    var body: some View {
        NavigationStack {
            List {
                if vm.accounts.isEmpty {
                    ContentUnavailableView("Add an account first", systemImage: "creditcard",
                                           description: Text("Go to More › Accounts to create one."))
                } else if vm.sections.isEmpty {
                    ContentUnavailableView(vm.searchText.isEmpty && vm.kindFilter == nil && vm.accountFilter == nil ? "No Transactions" : "No Results",
                                           systemImage: "list.bullet.rectangle")
                }
                ForEach(vm.sections) { section in
                    Section(section.day.formatted(date: .complete, time: .omitted)) {
                        ForEach(section.items) { t in
                            Button { editing = t } label: { TransactionRow(transaction: t, currencyCode: vm.currencyCode) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button(role: .destructive) { vm.delete(t) } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                }
            }
            .accessibilityIdentifier("transactionList")
            .navigationTitle("Transactions")
            .searchable(text: $vm.searchText, prompt: "Search payee, note, category")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Type", selection: $vm.kindFilter) {
                            Text("All Types").tag(TransactionKind?.none)
                            ForEach(TransactionKind.allCases) { Text($0.title).tag(TransactionKind?.some($0)) }
                        }
                        Picker("Account", selection: $vm.accountFilter) {
                            Text("All Accounts").tag(UUID?.none)
                            ForEach(vm.accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    } label: {
                        Label("Filter", systemImage: (vm.kindFilter != nil || vm.accountFilter != nil)
                              ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button { showQuickAdd = true } label: { Label("Quick Add", systemImage: "sparkles") }
                        .disabled(vm.accounts.isEmpty).accessibilityIdentifier("quickAddButton")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Label("Add Transaction", systemImage: "plus") }
                        .disabled(vm.accounts.isEmpty)
                        .accessibilityIdentifier("addTransactionButton")
                }
            }
            .sheet(isPresented: $showAdd) { TransactionFormView(env: env) }
            .sheet(isPresented: $showQuickAdd) { QuickAddView(env: env) }
            .sheet(item: $editing) { TransactionFormView(env: env, editing: $0) }
            .task(id: env.store.changeToken) { vm.reload() }
            .errorAlert($vm.errorMessage)
        }
    }
}

struct TransactionFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: TransactionFormViewModel

    init(env: AppEnvironment, editing: Transaction? = nil) {
        self.env = env
        _vm = State(initialValue: TransactionFormViewModel(store: env.store, editing: editing))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $vm.kind) {
                        ForEach(TransactionKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("kindPicker")
                    HStack {
                        Text(vm.currencyCode).foregroundStyle(.secondary)
                        TextField("0.00", text: $vm.amountText)
                            .keyboardType(.decimalPad)
                            .font(.title2.monospacedDigit())
                            .accessibilityIdentifier("amountField")
                    }
                }
                Section {
                    Picker(vm.kind == .transfer ? "From" : "Account", selection: $vm.accountID) {
                        ForEach(vm.accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    .accessibilityIdentifier("accountPicker")
                    if vm.kind == .transfer {
                        Picker("To", selection: $vm.destinationID) {
                            Text("Select").tag(UUID?.none)
                            ForEach(vm.accounts.filter { $0.id != vm.accountID }) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        .accessibilityIdentifier("destinationPicker")
                    } else {
                        Picker("Category", selection: $vm.categoryID) {
                            Text("Uncategorized").tag(UUID?.none)
                            ForEach(vm.availableCategories) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        .accessibilityIdentifier("categoryPicker")
                        if !vm.availableSubcategories.isEmpty {
                            Picker("Subcategory", selection: $vm.subcategoryID) {
                                Text("None").tag(UUID?.none)
                                ForEach(vm.availableSubcategories) { Text($0.name).tag(UUID?.some($0.id)) }
                            }
                        }
                    }
                }
                Section {
                    DatePicker("Date", selection: $vm.date, displayedComponents: [.date, .hourAndMinute])
                    if vm.kind != .transfer { TextField("Payee", text: $vm.payee) }
                    TextField("Note", text: $vm.note, axis: .vertical)
                }
            }
            .navigationTitle(vm.editing == nil ? "New Transaction" : "Edit Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveTransactionButton")
                }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

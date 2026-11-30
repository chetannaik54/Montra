import SwiftUI

struct RecurringView: View {
    let env: AppEnvironment
    @State private var vm: RecurringViewModel
    @State private var showAdd = false
    @State private var editing: RecurringTransaction?

    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: RecurringViewModel(store: env.store)) }

    var body: some View {
        List {
            if vm.items.isEmpty {
                ContentUnavailableView("No Recurring Transactions", systemImage: "repeat",
                                       description: Text("Salary, rent and other repeating items are posted automatically."))
            }
            ForEach(vm.items) { r in
                Button { editing = r } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(r.title)
                            Text("\(r.frequency.title) · next \(r.nextDueDate.formatted(date: .abbreviated, time: .omitted))\(r.isActive ? "" : " · Paused")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        MoneyText(amount: r.amount, currencyCode: vm.currencyCode)
                            .foregroundStyle(r.kind == .income ? .green : .primary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button(role: .destructive) { vm.delete(r) } label: { Label("Delete", systemImage: "trash") }
                    Button { vm.toggle(r) } label: { Label(r.isActive ? "Pause" : "Resume", systemImage: r.isActive ? "pause" : "play") }.tint(.orange)
                }
            }
        }
        .navigationTitle("Recurring")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { showAdd = true } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("addRecurringButton") } }
        .sheet(isPresented: $showAdd) { RecurringFormView(env: env) }
        .sheet(item: $editing) { RecurringFormView(env: env, editing: $0) }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct RecurringFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: RecurringFormViewModel
    init(env: AppEnvironment, editing: RecurringTransaction? = nil) {
        self.env = env; _vm = State(initialValue: RecurringFormViewModel(store: env.store, editing: editing))
    }
    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $vm.kind) { ForEach(vm.kinds) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                TextField("Title (e.g. Rent)", text: $vm.title).accessibilityIdentifier("recurringTitle")
                HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Amount", text: $vm.amountText).keyboardType(.decimalPad).accessibilityIdentifier("recurringAmount") }
                Picker("Repeats", selection: $vm.frequency) { ForEach(Frequency.allCases) { Text($0.title).tag($0) } }
                DatePicker("Starts", selection: $vm.startDate, displayedComponents: .date)
                Toggle("Ends", isOn: $vm.hasEnd)
                if vm.hasEnd { DatePicker("End date", selection: $vm.endDate, displayedComponents: .date) }
                Picker("Account", selection: $vm.accountID) { ForEach(vm.accounts) { Text($0.name).tag(UUID?.some($0.id)) } }
                Picker("Category", selection: $vm.categoryID) {
                    Text("Uncategorized").tag(UUID?.none)
                    ForEach(vm.availableCategories) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
            .navigationTitle(vm.editing == nil ? "New Recurring" : "Edit Recurring").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveRecurring") }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

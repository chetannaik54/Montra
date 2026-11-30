import SwiftUI

struct SubscriptionsView: View {
    let env: AppEnvironment
    @State private var vm: SubscriptionsViewModel
    @State private var showAdd = false
    @State private var editing: Subscription?
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: SubscriptionsViewModel(store: env.store)) }

    var body: some View {
        List {
            if !vm.active.isEmpty {
                Section("Total") {
                    LabeledContent("Per month") { MoneyText(amount: vm.monthlyTotal, currencyCode: vm.currencyCode).bold() }
                    LabeledContent("Per year") { MoneyText(amount: vm.annualTotal, currencyCode: vm.currencyCode) }
                }
            }
            if vm.items.isEmpty { ContentUnavailableView("No Subscriptions", systemImage: "arrow.triangle.2.circlepath") }
            Section {
                ForEach(vm.items) { s in
                    Button { editing = s } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(s.name)
                                Text("\(s.billingCycle.title) · next \(s.nextBillingDate.formatted(date: .abbreviated, time: .omitted))\(s.isActive ? "" : " · Paused")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            MoneyText(amount: s.amount, currencyCode: vm.currencyCode)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .leading) { Button { vm.markPaid(s) } label: { Label("Paid", systemImage: "checkmark") }.tint(.green) }
                    .swipeActions {
                        Button(role: .destructive) { vm.delete(s) } label: { Label("Delete", systemImage: "trash") }
                        Button { vm.toggle(s) } label: { Label(s.isActive ? "Pause" : "Resume", systemImage: "pause") }.tint(.orange)
                    }
                }
            } footer: { if !vm.items.isEmpty { Text("Swipe right to record a payment and move to the next billing date.") } }
        }
        .navigationTitle("Subscriptions")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { showAdd = true } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("addSubscriptionButton") } }
        .sheet(isPresented: $showAdd) { SubscriptionFormView(env: env) }
        .sheet(item: $editing) { SubscriptionFormView(env: env, editing: $0) }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct SubscriptionFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: SubscriptionFormViewModel
    init(env: AppEnvironment, editing: Subscription? = nil) { self.env = env; _vm = State(initialValue: SubscriptionFormViewModel(store: env.store, editing: editing)) }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. Netflix)", text: $vm.name).accessibilityIdentifier("subscriptionName")
                HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Amount", text: $vm.amountText).keyboardType(.decimalPad).accessibilityIdentifier("subscriptionAmount") }
                Picker("Billing cycle", selection: $vm.cycle) { ForEach(Frequency.billingCycles) { Text($0.title).tag($0) } }
                DatePicker("Next billing", selection: $vm.nextBilling, displayedComponents: .date)
                Stepper("Remind \(vm.reminderDays) day\(vm.reminderDays == 1 ? "" : "s") before", value: $vm.reminderDays, in: 0...14)
                Picker("Pay from", selection: $vm.accountID) { Text("None").tag(UUID?.none); ForEach(vm.accounts) { Text($0.name).tag(UUID?.some($0.id)) } }
                Picker("Category", selection: $vm.categoryID) { Text("Uncategorized").tag(UUID?.none); ForEach(vm.categories) { Text($0.name).tag(UUID?.some($0.id)) } }
            }
            .navigationTitle(vm.editing == nil ? "New Subscription" : "Edit Subscription").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveSubscription") }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

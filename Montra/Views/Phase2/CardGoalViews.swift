import SwiftUI

struct CardsView: View {
    let env: AppEnvironment
    @State private var vm: CardsViewModel
    @State private var showAdd = false
    @State private var editing: CreditCard?
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: CardsViewModel(store: env.store)) }
    var body: some View {
        List {
            if vm.rows.isEmpty { ContentUnavailableView("No Credit Cards", systemImage: "creditcard") }
            ForEach(vm.rows) { row in
                Button { editing = row.card } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(row.card.name).font(.headline); Spacer(); MoneyText(amount: row.owed, currencyCode: vm.currencyCode).foregroundStyle(row.owed > 0 ? .red : .primary) }
                        ProgressView(value: min(max(Money.double(row.utilization), 0), 1)).tint(row.utilization > Decimal(string: "0.8")! ? .red : (row.utilization > Decimal(string: "0.3")! ? .orange : .green)).accessibilityHidden(true)
                        Text("\(Money.percent(row.utilization)) of \(Money.format(row.card.creditLimit, currencyCode: vm.currencyCode)) used · \(Money.format(row.available, currencyCode: vm.currencyCode)) available")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Statement \(row.nextStatement.formatted(date: .abbreviated, time: .omitted)) · Due \(row.nextDue.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .swipeActions { Button(role: .destructive) { vm.delete(row.card) } label: { Label("Delete", systemImage: "trash") } }
            }
        }
        .navigationTitle("Credit Cards")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { showAdd = true } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("addCardButton") } }
        .sheet(isPresented: $showAdd) { CardFormView(env: env) }
        .sheet(item: $editing) { CardFormView(env: env, editing: $0) }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct CardFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: CardFormViewModel
    init(env: AppEnvironment, editing: CreditCard? = nil) { self.env = env; _vm = State(initialValue: CardFormViewModel(store: env.store, editing: editing)) }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Card name", text: $vm.name).accessibilityIdentifier("cardName")
                HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Credit limit", text: $vm.limitText).keyboardType(.decimalPad).accessibilityIdentifier("cardLimit") }
                if vm.editing == nil {
                    HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Currently owed (optional)", text: $vm.owedText).keyboardType(.decimalPad) }
                }
                Stepper("Statement day: \(vm.statementDay)", value: $vm.statementDay, in: 1...31)
                Stepper("Payment due day: \(vm.dueDay)", value: $vm.dueDay, in: 1...31)
                HStack { TextField("Interest rate (optional)", text: $vm.rateText).keyboardType(.decimalPad); Text("% p.a.").foregroundStyle(.secondary) }
            }
            .navigationTitle(vm.editing == nil ? "New Card" : "Edit Card").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveCard") }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

struct GoalsView: View {
    let env: AppEnvironment
    @State private var vm: GoalsViewModel
    @State private var showAdd = false
    @State private var editing: SavingsGoal?
    @State private var contributing: SavingsGoal?
    @State private var amountText = ""
    @State private var withdraw = false
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: GoalsViewModel(store: env.store)) }
    var body: some View {
        List {
            if vm.goals.isEmpty { ContentUnavailableView("No Savings Goals", systemImage: "target") }
            ForEach(vm.goals) { g in
                let p = vm.progress(g)
                VStack(alignment: .leading, spacing: 6) {
                    HStack { IconBadge(systemName: g.isCompleted ? "checkmark" : g.iconName, colorHex: g.colorHex); Text(g.name).font(.headline); Spacer()
                        Text(Money.percent(p.fraction)).monospacedDigit() }
                    ProgressView(value: min(max(Money.double(p.fraction), 0), 1)).tint(Color(hex: g.colorHex)).accessibilityHidden(true)
                    Text("\(Money.format(g.savedAmount, currencyCode: vm.currencyCode)) of \(Money.format(g.targetAmount, currencyCode: vm.currencyCode))")
                        .font(.caption).foregroundStyle(.secondary)
                    if let m = vm.monthlyNeeded(g), !p.isComplete {
                        Text("Save \(Money.format(m, currencyCode: vm.currencyCode))/month to reach it by \(g.targetDate?.formatted(date: .abbreviated, time: .omitted) ?? "")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Add Money") { withdraw = false; amountText = ""; contributing = g }.buttonStyle(.bordered).accessibilityIdentifier("addMoney-\(g.name)")
                        Button("Withdraw") { withdraw = true; amountText = ""; contributing = g }.buttonStyle(.bordered)
                        Spacer()
                        Button("Edit") { editing = g }.buttonStyle(.borderless)
                    }.font(.caption)
                }
                .accessibilityElement(children: .contain)
                .swipeActions { Button(role: .destructive) { vm.delete(g) } label: { Label("Delete", systemImage: "trash") } }
            }
        }
        .navigationTitle("Savings Goals")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { showAdd = true } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("addGoalButton") } }
        .sheet(isPresented: $showAdd) { GoalFormView(env: env) }
        .sheet(item: $editing) { GoalFormView(env: env, editing: $0) }
        .alert(withdraw ? "Withdraw" : "Add Money", isPresented: Binding(get: { contributing != nil }, set: { if !$0 { contributing = nil } })) {
            TextField("Amount", text: $amountText).keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) {}
            Button("Save") { if let g = contributing { _ = vm.contribute(g, amountText: amountText, withdraw: withdraw) } }
        }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct GoalFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: GoalFormViewModel
    init(env: AppEnvironment, editing: SavingsGoal? = nil) { self.env = env; _vm = State(initialValue: GoalFormViewModel(store: env.store, editing: editing)) }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Goal name", text: $vm.name).accessibilityIdentifier("goalName")
                HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Target amount", text: $vm.targetText).keyboardType(.decimalPad).accessibilityIdentifier("goalTarget") }
                HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Already saved (optional)", text: $vm.savedText).keyboardType(.decimalPad) }
                Toggle("Target date", isOn: $vm.hasDate)
                if vm.hasDate { DatePicker("Date", selection: $vm.targetDate, in: Date()..., displayedComponents: .date) }
                Section("Color") { SwatchPicker(selection: $vm.colorHex) }
            }
            .navigationTitle(vm.editing == nil ? "New Goal" : "Edit Goal").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveGoal") }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

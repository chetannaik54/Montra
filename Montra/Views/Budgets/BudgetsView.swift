import SwiftUI

struct BudgetsView: View {
    let env: AppEnvironment
    @State private var vm: BudgetsViewModel
    @State private var showAdd = false
    @State private var editing: Budget?

    init(env: AppEnvironment) {
        self.env = env
        _vm = State(initialValue: BudgetsViewModel(store: env.store))
    }

    var body: some View {
        NavigationStack {
            List {
                if vm.rows.isEmpty {
                    ContentUnavailableView("No Budgets", systemImage: "chart.pie",
                                           description: Text("Set a spending limit for a category or for everything."))
                }
                ForEach(vm.rows) { row in
                    Button { editing = row.budget } label: { BudgetRowView(row: row, currencyCode: vm.currencyCode) }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) { vm.delete(row.budget) } label: { Label("Delete", systemImage: "trash") }
                        }
                }
            }
            .navigationTitle("Budgets")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Label("Add Budget", systemImage: "plus") }
                        .accessibilityIdentifier("addBudgetButton")
                }
            }
            .sheet(isPresented: $showAdd) { BudgetFormView(env: env) }
            .sheet(item: $editing) { BudgetFormView(env: env, editing: $0) }
            .task(id: env.store.changeToken) { vm.reload() }
            .errorAlert($vm.errorMessage)
        }
    }
}

struct BudgetFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: BudgetFormViewModel

    init(env: AppEnvironment, editing: Budget? = nil) {
        self.env = env
        _vm = State(initialValue: BudgetFormViewModel(store: env.store, editing: editing))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(vm.currencyCode).foregroundStyle(.secondary)
                        TextField("Limit", text: $vm.amountText)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("budgetAmountField")
                    }
                    Picker("Period", selection: $vm.period) {
                        ForEach(BudgetPeriod.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Category", selection: $vm.categoryID) {
                        Text("All Expenses").tag(UUID?.none)
                        ForEach(vm.categories) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    .accessibilityIdentifier("budgetCategoryPicker")
                }
                Section {
                    VStack(alignment: .leading) {
                        Text("Warn at \(Int(vm.warningPercent))%")
                        Slider(value: $vm.warningPercent, in: 50...100, step: 5)
                            .accessibilityLabel("Warning threshold")
                            .accessibilityValue("\(Int(vm.warningPercent)) percent")
                    }
                }
            }
            .navigationTitle(vm.editing == nil ? "New Budget" : "Edit Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveBudgetButton")
                }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

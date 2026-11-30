import SwiftUI

struct DashboardView: View {
    let env: AppEnvironment
    @State private var vm: DashboardViewModel
    @State private var showAddTransaction = false
    @State private var showAddAccount = false

    init(env: AppEnvironment) {
        self.env = env
        _vm = State(initialValue: DashboardViewModel(store: env.store))
    }

    var body: some View {
        NavigationStack {
            List {
                if vm.accountRows.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("Welcome to Montra", systemImage: "wallet.pass.fill")
                        } description: {
                            Text("Add your first account to start tracking. Everything stays on this device.")
                        } actions: {
                            Button("Add Account") { showAddAccount = true }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("emptyAddAccountButton")
                        }
                    }
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Net Balance").font(.subheadline).foregroundStyle(.secondary)
                            MoneyText(amount: vm.netBalance, currencyCode: vm.currencyCode)
                                .font(.largeTitle.bold())
                                .accessibilityIdentifier("netBalance")
                        }
                        .accessibilityElement(children: .combine)
                        HStack {
                            summary("Income", vm.monthTotals.income, .green)
                            Divider()
                            summary("Expenses", vm.monthTotals.expense, .red)
                        }
                    } header: { Text("This Month") }

                    Section("Accounts") {
                        ForEach(vm.accountRows) { AccountRowView(row: $0, currencyCode: vm.currencyCode) }
                    }
                    if !vm.budgetRows.isEmpty {
                        Section("Budgets") {
                            ForEach(vm.budgetRows) { BudgetRowView(row: $0, currencyCode: vm.currencyCode) }
                        }
                    }
                    if !vm.topSpending.isEmpty {
                        Section("Top Spending This Month") {
                            ForEach(vm.topSpending) { slice in
                                HStack {
                                    Circle().fill(Color(hex: slice.colorHex)).frame(width: 12, height: 12).accessibilityHidden(true)
                                    Text(slice.name)
                                    Spacer()
                                    MoneyText(amount: slice.total, currencyCode: vm.currencyCode)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    Section("Recent") {
                        if vm.recent.isEmpty { Text("No transactions yet").foregroundStyle(.secondary) }
                        ForEach(vm.recent) { TransactionRow(transaction: $0, currencyCode: vm.currencyCode) }
                    }
                }
            }
            .navigationTitle("Dashboard")
            .toolbar {
                if !vm.accountRows.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button { showAddTransaction = true } label: { Label("Add Transaction", systemImage: "plus") }
                            .accessibilityIdentifier("dashboardAddTransaction")
                    }
                }
            }
            .sheet(isPresented: $showAddTransaction) { TransactionFormView(env: env) }
            .sheet(isPresented: $showAddAccount) { AccountFormView(env: env) }
            .task(id: env.store.changeToken) { vm.reload() }
            .errorAlert($vm.errorMessage)
        }
    }

    private func summary(_ title: String, _ amount: Decimal, _ color: Color) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            MoneyText(amount: amount, currencyCode: vm.currencyCode).foregroundStyle(color).font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

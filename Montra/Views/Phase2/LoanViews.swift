import SwiftUI

struct LoansView: View {
    let env: AppEnvironment
    @State private var vm: LoansViewModel
    @State private var showAdd = false
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: LoansViewModel(store: env.store)) }

    var body: some View {
        List {
            if vm.rows.isEmpty { ContentUnavailableView("No Loans", systemImage: "banknote", description: Text("Add a loan to generate its EMI schedule.")) }
            ForEach(vm.rows) { row in
                NavigationLink { LoanDetailView(env: env, loan: row.loan) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(row.loan.name).font(.headline); Spacer(); MoneyText(amount: row.outstanding, currencyCode: vm.currencyCode) }
                        Text("\(row.paid)/\(row.loan.tenureMonths) paid\(row.loan.isClosed ? " · Closed" : "")").font(.caption).foregroundStyle(.secondary)
                        ProgressView(value: Double(row.paid), total: Double(max(row.loan.tenureMonths, 1))).accessibilityHidden(true)
                        if let n = row.nextDue {
                            Text("Next: \(Money.format(n.amount, currencyCode: vm.currencyCode)) on \(n.dueDate.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .swipeActions { Button(role: .destructive) { vm.delete(row.loan) } label: { Label("Delete", systemImage: "trash") } }
            }
        }
        .navigationTitle("Loans & EMI")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { showAdd = true } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("addLoanButton") } }
        .sheet(isPresented: $showAdd) { LoanFormView(env: env) }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct LoanFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: LoanFormViewModel
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: LoanFormViewModel(store: env.store)) }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Loan name", text: $vm.name).accessibilityIdentifier("loanName")
                    TextField("Lender (optional)", text: $vm.lender)
                    HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Loan amount", text: $vm.principalText).keyboardType(.decimalPad).accessibilityIdentifier("loanPrincipal") }
                    HStack { TextField("Interest rate", text: $vm.rateText).keyboardType(.decimalPad).accessibilityIdentifier("loanRate"); Text("% p.a.").foregroundStyle(.secondary) }
                    HStack { TextField("Tenure", text: $vm.monthsText).keyboardType(.numberPad).accessibilityIdentifier("loanMonths"); Text("months").foregroundStyle(.secondary) }
                    DatePicker("First EMI date", selection: $vm.firstDue, displayedComponents: .date)
                    Picker("Pay from", selection: $vm.accountID) { Text("None").tag(UUID?.none); ForEach(vm.accounts) { Text($0.name).tag(UUID?.some($0.id)) } }
                }
                if let emi = vm.previewEMI, let interest = vm.previewInterest {
                    Section("Preview") {
                        LabeledContent("Monthly EMI") { MoneyText(amount: emi, currencyCode: vm.currencyCode).bold() }
                        LabeledContent("Total interest") { MoneyText(amount: interest, currencyCode: vm.currencyCode) }
                    }
                }
            }
            .navigationTitle("New Loan").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveLoan") }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

struct LoanDetailView: View {
    let env: AppEnvironment
    @State private var vm: LoanDetailViewModel
    init(env: AppEnvironment, loan: Loan) { self.env = env; _vm = State(initialValue: LoanDetailViewModel(store: env.store, loan: loan)) }
    var body: some View {
        List {
            Section {
                LabeledContent("Outstanding principal") { MoneyText(amount: vm.outstanding, currencyCode: vm.currencyCode) }
                LabeledContent("Rate") { Text("\(Money.editableString(vm.loan.annualInterestRate))% p.a.") }
                Picker("Pay from", selection: $vm.payFromID) { ForEach(vm.accounts) { Text($0.name).tag(UUID?.some($0.id)) } }
            }
            Section("Schedule") {
                ForEach(vm.emis) { e in
                    HStack {
                        VStack(alignment: .leading) {
                            Text("#\(e.installmentNumber) · \(e.dueDate.formatted(date: .abbreviated, time: .omitted))")
                            Text("Principal \(Money.format(e.principalComponent, currencyCode: vm.currencyCode)) · Interest \(Money.format(e.interestComponent, currencyCode: vm.currencyCode))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            MoneyText(amount: e.amount, currencyCode: vm.currencyCode)
                            if e.isPaid {
                                Button("Undo") { vm.undo(e) }.font(.caption)
                            } else {
                                Button("Mark Paid") { vm.pay(e) }.font(.caption).buttonStyle(.bordered)
                                    .accessibilityIdentifier("payEMI\(e.installmentNumber)")
                            }
                        }
                    }
                    .opacity(e.isPaid ? 0.55 : 1)
                    .accessibilityElement(children: .contain)
                }
            }
        }
        .navigationTitle(vm.loan.name)
        .errorAlert($vm.errorMessage)
    }
}

import SwiftUI
import Charts

struct InsightsView: View {
    let env: AppEnvironment
    @State private var vm: InsightsViewModel
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: InsightsViewModel(store: env.store)) }

    var body: some View {
        List {
            if let r = vm.report {
                Section {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 10)
                            Circle().trim(from: 0, to: Double(r.health.score) / 100).stroke(color(r.health.score), style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                            Text("\(r.health.score)").font(.title.bold()).monospacedDigit().accessibilityIdentifier("healthScore")
                        }.frame(width: 84, height: 84)
                        VStack(alignment: .leading) {
                            Text("Financial Health").font(.headline)
                            Text(r.health.label).foregroundStyle(color(r.health.score))
                            if r.limitedData { Text("Based on limited data").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Financial health score \(r.health.score) out of 100, \(r.health.label)")
                    ForEach(r.health.components) { c in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(c.title); Spacer(); Text("\(c.score)/100").monospacedDigit().foregroundStyle(.secondary) }
                            ProgressView(value: Double(c.score), total: 100).tint(color(c.score)).accessibilityHidden(true)
                            Text(c.detail).font(.caption).foregroundStyle(.secondary)
                        }.accessibilityElement(children: .combine)
                    }
                }
                Section("Insights") {
                    if r.insights.isEmpty { Text("Nothing notable yet. Keep logging transactions.").foregroundStyle(.secondary) }
                    ForEach(r.insights) { i in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: icon(i.severity)).foregroundStyle(tint(i.severity)).accessibilityHidden(true)
                            VStack(alignment: .leading) { Text(i.title).font(.subheadline.bold()); Text(i.detail).font(.caption).foregroundStyle(.secondary) }
                        }.accessibilityElement(children: .combine)
                    }
                }
                if !r.categoryChanges.isEmpty {
                    Section("Spending vs last month") {
                        ForEach(r.categoryChanges.prefix(6), id: \.name) { c in
                            HStack {
                                Text(c.name); Spacer()
                                VStack(alignment: .trailing) {
                                    MoneyText(amount: c.change.current, currencyCode: vm.currencyCode)
                                    Text(c.change.percentChange.map { ($0 >= 0 ? "+" : "") + Money.percent($0) } ?? "new").font(.caption)
                                        .foregroundStyle(c.change.delta > 0 ? .red : .green)
                                }
                            }.accessibilityElement(children: .combine)
                        }
                    }
                }
                if !r.topPayees.isEmpty {
                    Section("Top payees this month") {
                        ForEach(r.topPayees) { p in HStack { Text(p.payee); Text("×\(p.count)").foregroundStyle(.secondary); Spacer(); MoneyText(amount: p.total, currencyCode: vm.currencyCode) }.accessibilityElement(children: .combine) }
                    }
                }
                Section { LabeledContent("Average daily spend (this month)") { MoneyText(amount: r.avgDailySpend, currencyCode: vm.currencyCode) } }
            }
            Section { Text("All analysis runs on this device from your own data. Nothing is uploaded.").font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle("Insights")
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
    private func color(_ s: Int) -> Color { s >= 80 ? .green : (s >= 60 ? .mint : (s >= 40 ? .orange : .red)) }
    private func icon(_ s: Insight.Severity) -> String {
        switch s { case .positive: return "checkmark.seal.fill"; case .info: return "info.circle.fill"; case .warning: return "exclamationmark.triangle.fill"; case .critical: return "exclamationmark.octagon.fill" }
    }
    private func tint(_ s: Insight.Severity) -> Color {
        switch s { case .positive: return .green; case .info: return .blue; case .warning: return .orange; case .critical: return .red }
    }
}

struct ForecastView: View {
    let env: AppEnvironment
    @State private var vm: ForecastViewModel
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: ForecastViewModel(store: env.store)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Horizon", selection: $vm.days) { Text("30 days").tag(30); Text("60 days").tag(60); Text("90 days").tag(90) }
                    .pickerStyle(.segmented).onChange(of: vm.days) { _, _ in vm.reload() }
                if let f = vm.forecast {
                    Chart {
                        ForEach(f.points) { p in
                            LineMark(x: .value("Date", p.date), y: .value("Balance", Money.double(p.balance)))
                            AreaMark(x: .value("Date", p.date), y: .value("Balance", Money.double(p.balance))).opacity(0.15)
                        }
                        RuleMark(y: .value("Zero", 0)).foregroundStyle(.red.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    }
                    .frame(height: 220)
                    .accessibilityLabel("Projected balance chart")
                    .accessibilityValue("Ends at \(Money.format(f.endingBalance, currencyCode: vm.currencyCode)); lowest \(Money.format(f.lowestBalance, currencyCode: vm.currencyCode))")
                    VStack(alignment: .leading, spacing: 8) {
                        row("Projected balance", f.endingBalance)
                        row("Lowest point", f.lowestBalance, extra: f.lowestDate.map { $0.formatted(date: .abbreviated, time: .omitted) })
                        row("Scheduled income", f.scheduledIn)
                        row("Scheduled payments", f.scheduledOut)
                        row("Typical daily spending", f.dailyBaseline)
                        if let d = f.firstNegativeDate {
                            Label("Balance may go negative on \(d.formatted(date: .abbreviated, time: .omitted)).", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red).font(.subheadline).accessibilityIdentifier("forecastWarning")
                        } else {
                            Label("No shortfall expected in this period.", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.subheadline)
                        }
                    }
                    .padding().background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                    Text("Estimate: your recent day-to-day spending continues, plus recurring items, subscriptions and EMIs already scheduled. It covers cash, bank, savings and wallet accounts.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Cash-Flow Forecast")
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
    private func row(_ title: String, _ amount: Decimal, extra: String? = nil) -> some View {
        HStack { VStack(alignment: .leading) { Text(title); if let extra { Text(extra).font(.caption).foregroundStyle(.secondary) } }; Spacer()
            MoneyText(amount: amount, currencyCode: vm.currencyCode).foregroundStyle(amount < 0 ? .red : .primary) }
            .accessibilityElement(children: .combine)
    }
}

struct InvestmentsView: View {
    let env: AppEnvironment
    @State private var vm: InvestmentsViewModel
    @State private var showAdd = false
    @State private var editing: Asset?
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: InvestmentsViewModel(store: env.store)) }

    var body: some View {
        List {
            if vm.summary.holdings.isEmpty {
                ContentUnavailableView("No Investments", systemImage: "chart.line.uptrend.xyaxis", description: Text("Add holdings with their cost and current value to track gains and allocation."))
            } else {
                Section {
                    LabeledContent("Current value") { MoneyText(amount: vm.summary.totalValue, currencyCode: vm.currencyCode).bold() }
                    LabeledContent("Invested") { MoneyText(amount: vm.summary.totalCost, currencyCode: vm.currencyCode) }
                    LabeledContent("Gain / loss") {
                        VStack(alignment: .trailing) {
                            MoneyText(amount: vm.summary.gain, currencyCode: vm.currencyCode).foregroundStyle(vm.summary.gain < 0 ? .red : .green)
                            if let r = vm.summary.returnFraction { Text(Money.percent(r)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                Section("Allocation") {
                    Chart(vm.allocation, id: \.type) { a in
                        SectorMark(angle: .value("Value", Money.double(a.value)), innerRadius: .ratio(0.6), angularInset: 1.5).foregroundStyle(by: .value("Type", a.type.title))
                    }.frame(height: 180).accessibilityLabel("Allocation chart")
                        .accessibilityValue(vm.allocation.map { "\($0.type.title) \(Money.percent($0.weight))" }.joined(separator: ", "))
                }
                Section("Holdings") {
                    ForEach(vm.summary.holdings) { h in
                        Button { editing = vm.assets.first { $0.name == h.name } } label: {
                            HStack {
                                VStack(alignment: .leading) { Text(h.name); Text("\(h.type.title) · \(Money.percent(h.weight)) of portfolio").font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                VStack(alignment: .trailing) {
                                    MoneyText(amount: h.currentValue, currencyCode: vm.currencyCode)
                                    Text("\(h.gain >= 0 ? "+" : "")\(Money.format(h.gain, currencyCode: vm.currencyCode))" + (h.returnFraction.map { " (\(Money.percent($0)))" } ?? ""))
                                        .font(.caption).foregroundStyle(h.gain < 0 ? .red : .green)
                                }
                            }.accessibilityElement(children: .combine)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Investments")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { showAdd = true } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("addInvestmentButton") } }
        .sheet(isPresented: $showAdd) { AssetFormView(env: env) }
        .sheet(item: $editing) { AssetFormView(env: env, editing: $0) }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct QuickAddView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: QuickAddViewModel
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: QuickAddViewModel(store: env.store)) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. spent 12.50 on coffee at Starbucks yesterday", text: $vm.text, axis: .vertical)
                        .lineLimit(2...4).accessibilityIdentifier("quickAddField")
                } footer: { Text("Try: “received salary 5000 in Bank”, “transfer 200 from Bank to Cash”, “paid 1,200 rent on 1 March”.") }
                if let p = vm.parsed {
                    Section("Understood") {
                        LabeledContent("Type", value: p.kind.title)
                        LabeledContent("Amount") { MoneyText(amount: p.amount, currencyCode: vm.currencyCode) }.accessibilityIdentifier("parsedAmount")
                        LabeledContent("Date", value: p.date.formatted(date: .abbreviated, time: .omitted))
                        if p.kind == .transfer, let to = vm.destinationName { LabeledContent("To", value: to) }
                        if let c = vm.categoryName { LabeledContent("Category", value: c + (vm.subcategoryName.map { " › \($0)" } ?? "")) }
                        if !p.payee.isEmpty { LabeledContent("Payee", value: p.payee) }
                        Picker(p.kind == .transfer ? "From" : "Account", selection: $vm.accountID) {
                            ForEach(vm.accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        Text("Confidence \(p.confidence)%").font(.caption).foregroundStyle(.secondary)
                    }
                } else if !vm.text.isEmpty {
                    Section { Text("Include an amount, e.g. “12.50”.").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Quick Add").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if vm.save() { dismiss() } }.disabled(vm.parsed == nil).accessibilityIdentifier("quickAddSave") }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

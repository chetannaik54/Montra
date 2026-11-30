import SwiftUI
import Charts

struct ReportsView: View {
    let env: AppEnvironment
    @State private var vm: ReportsViewModel

    init(env: AppEnvironment) {
        self.env = env
        _vm = State(initialValue: ReportsViewModel(store: env.store))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Range", selection: $vm.range) {
                        ForEach(ReportRange.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: vm.range) { _, _ in vm.reload() }

                    totalsCard
                    spendingCard
                    trendCard
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Reports")
            .task(id: env.store.changeToken) { vm.reload() }
            .errorAlert($vm.errorMessage)
        }
    }

    private var totalsCard: some View {
        card {
            HStack {
                stat("Income", vm.totals.income, .green)
                stat("Expenses", vm.totals.expense, .red)
                stat("Net", vm.totals.net, vm.totals.net < 0 ? .red : .primary)
            }
            if let rate = vm.totals.savingsRate {
                Text("Savings rate: \(Money.percent(rate))").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func stat(_ title: String, _ amount: Decimal, _ color: Color) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            MoneyText(amount: amount, currencyCode: vm.currencyCode).font(.subheadline.bold()).foregroundStyle(color)
                .minimumScaleFactor(0.7).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var spendingCard: some View {
        card {
            Text("Spending by Category").font(.headline)
            if vm.spending.isEmpty {
                Text("No expenses in this period.").foregroundStyle(.secondary)
            } else {
                Chart(vm.spending) { s in
                    SectorMark(angle: .value("Amount", Money.double(s.total)), innerRadius: .ratio(0.6), angularInset: 1.5)
                        .foregroundStyle(Color(hex: s.colorHex))
                        .cornerRadius(4)
                }
                .frame(height: 220)
                .accessibilityLabel("Spending by category donut chart")
                .accessibilityValue(vm.spending.map { "\($0.name) \(Money.format($0.total, currencyCode: vm.currencyCode))" }.joined(separator: ", "))

                let total = vm.spending.reduce(Decimal(0)) { $0 + $1.total }
                ForEach(vm.spending) { s in
                    HStack {
                        Circle().fill(Color(hex: s.colorHex)).frame(width: 12, height: 12).accessibilityHidden(true)
                        Text(s.name)
                        Spacer()
                        MoneyText(amount: s.total, currencyCode: vm.currencyCode)
                        Text(Money.percent(total > 0 ? s.total / total : 0)).foregroundStyle(.secondary).font(.caption)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private struct Bar: Identifiable { let id = UUID(); let month: Date; let series: String; let value: Double }

    private var trendCard: some View {
        let bars = vm.monthly.flatMap { p in
            [Bar(month: p.monthStart, series: "Income", value: Money.double(p.income)),
             Bar(month: p.monthStart, series: "Expenses", value: Money.double(p.expense))]
        }
        return card {
            Text("Income vs Expenses").font(.headline)
            Chart(bars) { b in
                BarMark(x: .value("Month", b.month, unit: .month), y: .value("Amount", b.value))
                    .foregroundStyle(by: .value("Type", b.series))
                    .position(by: .value("Type", b.series))
            }
            .chartForegroundStyleScale(["Income": Color.green, "Expenses": Color.red])
            .frame(height: 200)
            .accessibilityLabel("Monthly income versus expenses bar chart")
            .accessibilityValue(vm.monthly.map {
                "\($0.monthStart.formatted(.dateTime.month(.wide))): income \(Money.format($0.income, currencyCode: vm.currencyCode)), expenses \(Money.format($0.expense, currencyCode: vm.currencyCode))"
            }.joined(separator: "; "))
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

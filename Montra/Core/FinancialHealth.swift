import Foundation

struct HealthInputs: Equatable {
    var monthlyIncome: Decimal        // average of recent complete months
    var monthlyExpense: Decimal
    var liquidBalance: Decimal        // cash/bank/savings/wallet balances
    var monthlyDebtPayments: Decimal  // EMIs etc.
    var budgetsTotal: Int
    var budgetsExceeded: Int
    var netWorth: Decimal
}

struct HealthComponent: Equatable, Identifiable {
    enum Kind: String { case savingsRate, emergencyFund, debtBurden, budgetAdherence, netWorth }
    let kind: Kind
    let score: Int          // 0...100
    let weight: Int
    let detail: String
    var id: String { kind.rawValue }
    var title: String {
        switch kind {
        case .savingsRate: return "Savings rate"
        case .emergencyFund: return "Emergency fund"
        case .debtBurden: return "Debt burden"
        case .budgetAdherence: return "Budget adherence"
        case .netWorth: return "Net worth"
        }
    }
}

struct HealthScore: Equatable {
    let score: Int
    let components: [HealthComponent]
    var label: String {
        switch score {
        case 80...: return "Excellent"
        case 60..<80: return "Good"
        case 40..<60: return "Fair"
        default: return "Needs attention"
        }
    }
}

struct Insight: Equatable, Identifiable {
    enum Severity: Int { case positive, info, warning, critical }
    let id: String
    let severity: Severity
    let title: String
    let detail: String
}

enum FinancialHealthCalculator {
    /// Linear 0...100 between `low` (→0) and `high` (→100).
    static func scale(_ x: Decimal, low: Decimal, high: Decimal) -> Int {
        guard high != low else { return x >= high ? 100 : 0 }
        let f = (x - low) / (high - low)
        let clamped = min(max(f, 0), 1)
        return Int(truncating: NSDecimalNumber(decimal: Money.rounded(clamped * 100, scale: 0)))
    }

    static func score(_ i: HealthInputs) -> HealthScore {
        var comps: [HealthComponent] = []

        // Savings rate (30): 0% → 0, 20%+ → 100
        if i.monthlyIncome > 0 {
            let rate = (i.monthlyIncome - i.monthlyExpense) / i.monthlyIncome
            comps.append(.init(kind: .savingsRate, score: scale(rate, low: 0, high: Decimal(string: "0.2")!), weight: 30,
                               detail: "You save \(Money.percent(Money.rounded(rate, scale: 4))) of income (goal 20%+)."))
        } else {
            comps.append(.init(kind: .savingsRate, score: 0, weight: 30, detail: "No income recorded in the period."))
        }

        // Emergency fund (25): 0 months → 0, 6+ months of expenses → 100
        if i.monthlyExpense > 0 {
            let months = i.liquidBalance / i.monthlyExpense
            comps.append(.init(kind: .emergencyFund, score: scale(months, low: 0, high: 6), weight: 25,
                               detail: "Liquid funds cover \(Money.rounded(max(months, 0), scale: 1)) months of spending (goal 6)."))
        } else {
            comps.append(.init(kind: .emergencyFund, score: i.liquidBalance > 0 ? 100 : 0, weight: 25, detail: "No spending recorded yet."))
        }

        // Debt burden (20): payments ≤10% of income → 100, ≥40% → 0
        if i.monthlyDebtPayments <= 0 {
            comps.append(.init(kind: .debtBurden, score: 100, weight: 20, detail: "No debt payments."))
        } else if i.monthlyIncome > 0 {
            let dti = i.monthlyDebtPayments / i.monthlyIncome
            comps.append(.init(kind: .debtBurden, score: 100 - scale(dti, low: Decimal(string: "0.1")!, high: Decimal(string: "0.4")!), weight: 20,
                               detail: "Debt payments are \(Money.percent(Money.rounded(dti, scale: 4))) of income (aim under 10–20%)."))
        } else {
            comps.append(.init(kind: .debtBurden, score: 0, weight: 20, detail: "Debt payments with no recorded income."))
        }

        // Budget adherence (15): only when budgets exist
        if i.budgetsTotal > 0 {
            let ok = i.budgetsTotal - i.budgetsExceeded
            comps.append(.init(kind: .budgetAdherence, score: scale(Decimal(ok) / Decimal(i.budgetsTotal), low: 0, high: 1), weight: 15,
                               detail: "\(ok) of \(i.budgetsTotal) budgets within limit."))
        }

        // Net worth (10)
        comps.append(.init(kind: .netWorth, score: i.netWorth > 0 ? 100 : 0, weight: 10,
                           detail: i.netWorth > 0 ? "Assets exceed liabilities." : "Liabilities exceed assets."))

        let totalWeight = comps.reduce(0) { $0 + $1.weight }
        let weighted = comps.reduce(0) { $0 + $1.score * $1.weight }
        let overall = totalWeight > 0 ? (weighted + totalWeight / 2) / totalWeight : 0   // integer rounding, 0...100
        return HealthScore(score: overall, components: comps)
    }
}

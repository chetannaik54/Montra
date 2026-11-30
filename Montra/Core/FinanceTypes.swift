import Foundation

enum TransactionKind: String, Codable, CaseIterable, Identifiable {
    case income, expense, transfer
    var id: String { rawValue }
    var title: String {
        switch self {
        case .income: return "Income"
        case .expense: return "Expense"
        case .transfer: return "Transfer"
        }
    }
}

enum CategoryKind: String, Codable, CaseIterable, Identifiable {
    case income, expense
    var id: String { rawValue }
    var title: String { self == .income ? "Income" : "Expense" }
    var transactionKind: TransactionKind { self == .income ? .income : .expense }
}

enum AccountType: String, Codable, CaseIterable, Identifiable {
    case cash, bank, savings, wallet, creditCard, investment, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cash: return "Cash"
        case .bank: return "Bank"
        case .savings: return "Savings"
        case .wallet: return "Wallet"
        case .creditCard: return "Credit Card"
        case .investment: return "Investment"
        case .other: return "Other"
        }
    }
    var defaultIcon: String {
        switch self {
        case .cash: return "banknote.fill"
        case .bank: return "building.columns.fill"
        case .savings: return "lock.fill"
        case .wallet: return "wallet.pass.fill"
        case .creditCard: return "creditcard.fill"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .other: return "ellipsis.circle.fill"
        }
    }
}

enum BudgetPeriod: String, Codable, CaseIterable, Identifiable {
    case weekly, monthly, yearly
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        let component: Calendar.Component
        switch self {
        case .weekly: component = .weekOfYear
        case .monthly: component = .month
        case .yearly: component = .year
        }
        return calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
    }
}

/// Lightweight value snapshot of a transaction, used by all calculations so
/// they are pure, fast and unit-testable without SwiftData.
struct TransactionValue: Equatable, Identifiable {
    let id: UUID
    let kind: TransactionKind
    let amount: Decimal            // always positive; `kind` gives direction
    let date: Date
    let accountID: UUID?
    let destinationAccountID: UUID?
    let categoryID: UUID?

    init(id: UUID = UUID(), kind: TransactionKind, amount: Decimal, date: Date,
         accountID: UUID? = nil, destinationAccountID: UUID? = nil, categoryID: UUID? = nil) {
        self.id = id; self.kind = kind; self.amount = amount; self.date = date
        self.accountID = accountID; self.destinationAccountID = destinationAccountID
        self.categoryID = categoryID
    }
}

struct PeriodTotals: Equatable {
    var income: Decimal = 0
    var expense: Decimal = 0
    var net: Decimal { income - expense }
    /// net / income, nil when there is no income.
    var savingsRate: Decimal? {
        income > 0 ? Money.rounded(net / income, scale: 4) : nil
    }
}

enum BudgetStatus: String, Equatable { case onTrack, warning, exceeded }

struct BudgetProgress: Equatable {
    let limit: Decimal
    let spent: Decimal
    let fraction: Decimal
    let status: BudgetStatus
    var remaining: Decimal { limit - spent }
    /// 0...1 for progress bars.
    var clampedFraction: Double { min(max(Money.double(fraction), 0), 1) }
}

struct CategorySpend: Equatable, Identifiable {
    let categoryID: UUID?
    let total: Decimal
    var id: UUID? { categoryID }
}

struct MonthlyPoint: Equatable, Identifiable {
    let monthStart: Date
    let income: Decimal
    let expense: Decimal
    var id: Date { monthStart }
}

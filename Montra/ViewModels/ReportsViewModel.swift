import Foundation
import Observation
import SwiftData

enum ReportRange: String, CaseIterable, Identifiable {
    case thisMonth, last3Months, last6Months, thisYear
    var id: String { rawValue }
    var title: String {
        switch self {
        case .thisMonth: return "This Month"
        case .last3Months: return "3 Months"
        case .last6Months: return "6 Months"
        case .thisYear: return "This Year"
        }
    }
    var months: Int {
        switch self {
        case .thisMonth: return 1
        case .last3Months: return 3
        case .last6Months: return 6
        case .thisYear: return 12
        }
    }

    func interval(now: Date, calendar: Calendar = .current) -> DateInterval {
        if self == .thisYear { return calendar.dateInterval(of: .year, for: now) ?? DateInterval(start: now, duration: 0) }
        let end = calendar.dateInterval(of: .month, for: now)?.end ?? now
        let start = calendar.date(byAdding: .month, value: -months, to: end) ?? now
        return DateInterval(start: start, end: end)
    }
}

@MainActor
@Observable
final class ReportsViewModel {
    private let store: MontraStore
    var range: ReportRange = .thisMonth
    var totals = PeriodTotals()
    var spending: [CategorySlice] = []
    var monthly: [MonthlyPoint] = []
    var currencyCode = "USD"
    var errorMessage: String?

    init(store: MontraStore) { self.store = store }

    func reload(now: Date = Date()) {
        do {
            currencyCode = store.currencyCode
            let transactions = try store.context.fetch(FetchDescriptor<Transaction>()).map(\.value)
            let categories = try store.context.fetch(FetchDescriptor<Category>())
            let interval = range.interval(now: now)
            totals = FinanceCalculator.totals(transactions, in: interval)
            spending = Snapshots.slices(FinanceCalculator.spendingByCategory(transactions, in: interval), categories: categories)
            monthly = FinanceCalculator.monthlySeries(transactions, months: max(range.months, 3), endingAt: now)
        } catch { errorMessage = error.localizedDescription }
    }
}

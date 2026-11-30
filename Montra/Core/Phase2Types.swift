import Foundation

enum Frequency: String, Codable, CaseIterable, Identifiable {
    case daily, weekly, biweekly, monthly, quarterly, yearly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        case .biweekly: return "Every 2 weeks"
        case .monthly: return "Monthly"
        case .quarterly: return "Quarterly"
        case .yearly: return "Yearly"
        }
    }
    /// Billing cycles offered for subscriptions.
    static let billingCycles: [Frequency] = [.weekly, .monthly, .quarterly, .yearly]

    /// `start` advanced by `k` periods. Always computed from the anchor (not iteratively), so a
    /// monthly item anchored on Jan 31 gives Feb 28, Mar 31 (no drift to the 28th).
    func date(from start: Date, adding k: Int, calendar: Calendar = .current) -> Date? {
        switch self {
        case .daily: return calendar.date(byAdding: .day, value: k, to: start)
        case .weekly: return calendar.date(byAdding: .day, value: 7 * k, to: start)
        case .biweekly: return calendar.date(byAdding: .day, value: 14 * k, to: start)
        case .monthly: return calendar.date(byAdding: .month, value: k, to: start)
        case .quarterly: return calendar.date(byAdding: .month, value: 3 * k, to: start)
        case .yearly: return calendar.date(byAdding: .year, value: k, to: start)
        }
    }
}

enum AssetType: String, Codable, CaseIterable, Identifiable {
    case property, vehicle, investment, gold, cash, other
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .property: return "house.fill"
        case .vehicle: return "car.fill"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .gold: return "seal.fill"
        case .cash: return "banknote.fill"
        case .other: return "shippingbox.fill"
        }
    }
}

enum LiabilityType: String, Codable, CaseIterable, Identifiable {
    case mortgage, personalLoan, studentLoan, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mortgage: return "Mortgage"
        case .personalLoan: return "Personal Loan"
        case .studentLoan: return "Student Loan"
        case .other: return "Other"
        }
    }
}

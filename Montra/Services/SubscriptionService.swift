import Foundation
import SwiftData

enum SubscriptionService {
    /// Records a charge as an expense and moves `nextBillingDate` forward one cycle.
    @MainActor
    static func markPaid(_ s: Subscription, context: ModelContext, on date: Date = Date(), calendar: Calendar = .current) {
        if let account = s.account {
            let t = Transaction(kind: .expense, amount: s.amount, date: date, note: "Subscription", payee: s.name)
            context.insert(t)
            t.account = account
            t.category = s.category
        }
        if let next = s.billingCycle.date(from: s.nextBillingDate, adding: 1, calendar: calendar) {
            s.nextBillingDate = next
        }
    }
}

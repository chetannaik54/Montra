import Foundation
import SwiftData

enum RecurringService {
    /// Creates the transactions that have fallen due for every active template (including
    /// catch-up after the app wasn't opened) and advances `nextDueDate`. Idempotent: a template
    /// never creates two transactions with the same date.
    @MainActor
    @discardableResult
    static func processDue(context: ModelContext, now: Date = Date(), calendar: Calendar = .current) throws -> Int {
        var created = 0
        for r in try context.fetch(FetchDescriptor<RecurringTransaction>()) where r.isActive {
            guard let account = r.account else { continue }
            let due = RecurrenceCalculator.occurrences(start: r.startDate, frequency: r.frequency, notBefore: r.nextDueDate,
                                                       through: now, endDate: r.endDate, calendar: calendar)
            let existing = Set(r.generatedTransactions.map { $0.date })
            for date in due where !existing.contains(date) {
                let t = Transaction(kind: r.kind, amount: r.amount, date: date, note: "Recurring", payee: r.title)
                context.insert(t)
                t.account = account
                t.category = r.category
                t.recurringSource = r
                created += 1
            }
            if let last = due.last {
                if let next = RecurrenceCalculator.next(start: r.startDate, frequency: r.frequency, after: last, calendar: calendar) {
                    r.nextDueDate = next
                }
            }
            if let end = r.endDate, r.nextDueDate > end { r.isActive = false }
        }
        if created > 0 || context.hasChanges { try context.save() }
        return created
    }
}

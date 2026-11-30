import Foundation

struct ReminderSource: Equatable {
    enum Kind: String { case subscription, emi, creditCardDue, recurring }
    let kind: Kind
    let id: UUID
    let title: String
    let amount: Decimal?
    let dueDate: Date
    let leadDays: Int
}

struct PlannedReminder: Equatable, Identifiable {
    let identifier: String
    let title: String
    let body: String
    let fireDate: Date
    var id: String { identifier }
}

enum ReminderPlanner {
    static let identifierPrefix = "montra."
    /// iOS keeps at most 64 pending local notifications; stay below that.
    static let maxPending = 60

    /// One reminder per source, at `hour`:00 local time, `leadDays` before the due date.
    /// Reminders whose fire time is already past are dropped; the earliest `maxPending` are kept.
    static func plan(_ sources: [ReminderSource], now: Date, currencyCode: String,
                     hour: Int = 9, calendar: Calendar = .current) -> [PlannedReminder] {
        var planned: [PlannedReminder] = []
        for s in sources {
            guard let day = calendar.date(byAdding: .day, value: -max(s.leadDays, 0), to: calendar.startOfDay(for: s.dueDate)),
                  let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), fire > now else { continue }
            let amountText = s.amount.map { " (\(Money.format($0, currencyCode: currencyCode)))" } ?? ""
            let when = s.leadDays == 0 ? "today" : "in \(s.leadDays) day\(s.leadDays == 1 ? "" : "s")"
            let verb: String
            switch s.kind {
            case .subscription: verb = "renews"
            case .emi: verb = "EMI due"
            case .creditCardDue: verb = "payment due"
            case .recurring: verb = "scheduled"
            }
            let stamp = Int(calendar.startOfDay(for: s.dueDate).timeIntervalSince1970)
            planned.append(PlannedReminder(
                identifier: "\(identifierPrefix)\(s.kind.rawValue).\(s.id.uuidString).\(stamp)",
                title: s.title, body: "\(s.title) \(verb) \(when)\(amountText)", fireDate: fire))
        }
        return Array(planned.sorted { $0.fireDate != $1.fireDate ? $0.fireDate < $1.fireDate : $0.identifier < $1.identifier }
            .prefix(maxPending))
    }
}

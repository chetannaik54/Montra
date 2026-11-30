import Foundation
import SwiftData
import UserNotifications

protocol NotificationCentering {
    func authorizationGranted() async -> Bool
    func requestAuthorization() async -> Bool
    func replaceAll(with reminders: [PlannedReminder]) async
    func removeAll() async
}

struct SystemNotificationCenter: NotificationCentering {
    private var center: UNUserNotificationCenter { .current() }

    func authorizationGranted() async -> Bool {
        let s = await center.notificationSettings().authorizationStatus
        return s == .authorized || s == .provisional
    }
    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
    func removeAll() async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(ReminderPlanner.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
    }
    func replaceAll(with reminders: [PlannedReminder]) async {
        await removeAll()
        for r in reminders {
            let content = UNMutableNotificationContent()
            content.title = r.title
            content.body = r.body
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: r.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: r.identifier, content: content, trigger: trigger))
        }
    }
}

enum ReminderSources {
    /// Gathers everything that should produce a reminder from the database.
    @MainActor
    static func collect(context: ModelContext, now: Date = Date(), calendar: Calendar = .current) throws -> [ReminderSource] {
        var out: [ReminderSource] = []
        for s in try context.fetch(FetchDescriptor<Subscription>()) where s.isActive {
            out.append(.init(kind: .subscription, id: s.id, title: s.name, amount: s.amount,
                             dueDate: s.nextBillingDate, leadDays: s.reminderDaysBefore))
        }
        for loan in try context.fetch(FetchDescriptor<Loan>()) where !loan.isClosed {
            if let next = loan.emis.filter({ !$0.isPaid }).min(by: { $0.dueDate < $1.dueDate }) {
                out.append(.init(kind: .emi, id: next.id, title: loan.name, amount: next.amount, dueDate: next.dueDate, leadDays: 2))
            }
        }
        for card in try context.fetch(FetchDescriptor<CreditCard>()) {
            let due = CreditCardCalculator.nextOccurrence(ofDay: card.dueDay, onOrAfter: now, calendar: calendar)
            out.append(.init(kind: .creditCardDue, id: card.id, title: card.name, amount: nil, dueDate: due, leadDays: 3))
        }
        for r in try context.fetch(FetchDescriptor<RecurringTransaction>()) where r.isActive && r.kind == .expense {
            out.append(.init(kind: .recurring, id: r.id, title: r.title, amount: r.amount, dueDate: r.nextDueDate, leadDays: 1))
        }
        return out
    }
}

@MainActor
struct ReminderService {
    var center: NotificationCentering = SystemNotificationCenter()

    /// Rebuilds all pending reminders. No-op (and clears) when notifications aren't authorised.
    @discardableResult
    func refresh(store: MontraStore, now: Date = Date()) async -> Int {
        guard await center.authorizationGranted() else { await center.removeAll(); return 0 }
        do {
            let sources = try ReminderSources.collect(context: store.context, now: now)
            let planned = ReminderPlanner.plan(sources, now: now, currencyCode: store.currencyCode)
            await center.replaceAll(with: planned)
            return planned.count
        } catch { return 0 }
    }
}

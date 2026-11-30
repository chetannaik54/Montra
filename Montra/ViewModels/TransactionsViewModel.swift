import Foundation
import Observation
import SwiftData

struct DaySection: Identifiable {
    let day: Date
    let items: [Transaction]
    var id: Date { day }
}

@MainActor
@Observable
final class TransactionsViewModel {
    private let store: MontraStore
    private var all: [Transaction] = []
    var searchText = ""
    var kindFilter: TransactionKind?
    var accountFilter: UUID?
    var accounts: [Account] = []
    var currencyCode = "USD"
    var errorMessage: String?

    init(store: MontraStore) { self.store = store }

    func reload() {
        do {
            currencyCode = store.currencyCode
            all = try store.context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]))
            accounts = try store.context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))
        } catch { errorMessage = error.localizedDescription }
    }

    var filtered: [Transaction] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.filter { t in
            if let kindFilter, t.kind != kindFilter { return false }
            if let accountFilter, t.account?.id != accountFilter, t.destinationAccount?.id != accountFilter { return false }
            guard !q.isEmpty else { return true }
            return t.note.lowercased().contains(q) || t.payee.lowercased().contains(q)
                || (t.category?.name.lowercased().contains(q) ?? false)
                || (t.subcategory?.name.lowercased().contains(q) ?? false)
                || (t.account?.name.lowercased().contains(q) ?? false)
        }
    }

    var sections: [DaySection] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { DaySection(day: $0, items: grouped[$0] ?? []) }
    }

    func delete(_ transaction: Transaction) {
        store.context.delete(transaction)
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }
}

@MainActor
@Observable
final class TransactionFormViewModel {
    private let store: MontraStore
    let editing: Transaction?

    var kind: TransactionKind = .expense { didSet { if kind != oldValue { kindChanged() } } }
    var amountText = ""
    var date = Date()
    var note = ""
    var payee = ""
    var accountID: UUID?
    var destinationID: UUID?
    var categoryID: UUID? { didSet { if categoryID != oldValue { subcategoryID = nil } } }
    var subcategoryID: UUID?
    var errorMessage: String?

    private(set) var accounts: [Account] = []
    private(set) var categories: [Category] = []

    init(store: MontraStore, editing: Transaction? = nil, defaultAccountID: UUID? = nil) {
        self.store = store
        self.editing = editing
        accounts = (try? store.context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)])))?.filter { !$0.isArchived || $0.id == editing?.account?.id } ?? []
        categories = (try? store.context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        if let t = editing {
            kind = t.kind
            amountText = Money.editableString(t.amount)
            date = t.date; note = t.note; payee = t.payee
            accountID = t.account?.id; destinationID = t.destinationAccount?.id
            categoryID = t.category?.id
            subcategoryID = t.subcategory?.id
        } else {
            accountID = defaultAccountID ?? accounts.first?.id
        }
    }

    var currencyCode: String { store.currencyCode }

    var availableCategories: [Category] {
        guard kind != .transfer else { return [] }
        let wanted: CategoryKind = kind == .income ? .income : .expense
        return categories.filter { $0.kind == wanted }
    }
    var availableSubcategories: [Subcategory] {
        guard let id = categoryID, let c = categories.first(where: { $0.id == id }) else { return [] }
        return c.subcategories.sorted { $0.sortOrder < $1.sortOrder }
    }

    private func kindChanged() {
        if let id = categoryID, !availableCategories.contains(where: { $0.id == id }) { categoryID = nil }
        if kind != .transfer { destinationID = nil }
    }

    private var parsedAmount: Decimal? {
        Money.parsePositive(amountText) ?? Money.fromCanonical(amountText).flatMap { $0 > 0 && Money.rounded($0) == $0 ? $0 : nil }
    }

    func save() -> Bool {
        let category = categories.first { $0.id == categoryID }
        do {
            let amount = try TransactionValidator.validate(kind: kind, amount: parsedAmount,
                                                            accountID: accountID, destinationID: destinationID,
                                                            categoryKind: category?.kind)
            guard let account = accounts.first(where: { $0.id == accountID }) else { throw ValidationError.missingAccount }
            let destination = kind == .transfer ? accounts.first(where: { $0.id == destinationID }) : nil
            if kind == .transfer, destination == nil { throw ValidationError.missingDestination }
            let sub = availableSubcategories.first { $0.id == subcategoryID }
            let cleanCategory = kind == .transfer ? nil : category

            if let t = editing {
                t.kind = kind; t.amount = amount; t.date = date
                t.note = note; t.payee = payee
                t.account = account; t.destinationAccount = destination
                t.category = cleanCategory; t.subcategory = kind == .transfer ? nil : sub
                t.updatedAt = Date()
            } else {
                let t = Transaction(kind: kind, amount: amount, date: date, note: note, payee: payee)
                store.context.insert(t)
                t.account = account; t.destinationAccount = destination
                t.category = cleanCategory; t.subcategory = kind == .transfer ? nil : sub
            }
            try store.save()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

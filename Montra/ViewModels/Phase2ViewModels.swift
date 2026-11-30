import Foundation
import Observation
import SwiftData

@MainActor private func fetchAccounts(_ store: MontraStore) -> [Account] {
    ((try? store.context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []).filter { !$0.isArchived }
}
@MainActor private func fetchCategories(_ store: MontraStore, kind: CategoryKind? = nil) -> [Category] {
    let all = (try? store.context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
    return kind.map { k in all.filter { $0.kind == k } } ?? all
}

// MARK: - Recurring

@MainActor @Observable
final class RecurringViewModel {
    private let store: MontraStore
    var items: [RecurringTransaction] = []
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    func reload() {
        currencyCode = store.currencyCode
        items = ((try? store.context.fetch(FetchDescriptor<RecurringTransaction>())) ?? []).sorted { $0.nextDueDate < $1.nextDueDate }
    }
    func toggle(_ r: RecurringTransaction) { r.isActive.toggle(); persist() }
    func delete(_ r: RecurringTransaction) { store.context.delete(r); persist() }
    /// Posts anything that is due now; returns count.
    func runDueNow() { do { _ = try RecurringService.processDue(context: store.context); try store.save() } catch { errorMessage = error.localizedDescription } }
    private func persist() { do { try store.save() } catch { errorMessage = error.localizedDescription } }
}

@MainActor @Observable
final class RecurringFormViewModel {
    private let store: MontraStore
    let editing: RecurringTransaction?
    var title = ""
    var kind: TransactionKind = .expense { didSet { if kind != oldValue { categoryID = nil } } }
    var amountText = ""
    var frequency: Frequency = .monthly
    var startDate = Date()
    var hasEnd = false
    var endDate = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    var accountID: UUID?
    var categoryID: UUID?
    var errorMessage: String?
    let accounts: [Account]
    let categories: [Category]

    init(store: MontraStore, editing: RecurringTransaction? = nil) {
        self.store = store; self.editing = editing
        accounts = fetchAccounts(store); categories = fetchCategories(store)
        accountID = accounts.first?.id
        if let r = editing {
            title = r.title; kind = r.kind; amountText = Money.editableString(r.amount); frequency = r.frequency
            startDate = r.startDate; accountID = r.account?.id; categoryID = r.category?.id
            if let e = r.endDate { hasEnd = true; endDate = e }
        }
    }
    var currencyCode: String { store.currencyCode }
    var availableCategories: [Category] { categories.filter { $0.kind.transactionKind == kind } }
    var kinds: [TransactionKind] { [.expense, .income] }

    func save() -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        guard let amount = Money.parseField(amountText, positive: true) else { errorMessage = ValidationError.invalidAmount.localizedDescription; return false }
        guard let account = accounts.first(where: { $0.id == accountID }) else { errorMessage = ValidationError.missingAccount.localizedDescription; return false }
        if hasEnd, endDate < startDate { errorMessage = "End date must be after the start date."; return false }
        let category = categories.first { $0.id == categoryID }
        do {
            let r: RecurringTransaction
            if let e = editing { r = e } else {
                r = RecurringTransaction(title: t, kind: kind, amount: amount, frequencyRaw: frequency.rawValue, startDate: startDate)
                store.context.insert(r)
            }
            r.title = t; r.kind = kind; r.amount = amount; r.frequency = frequency
            if editing != nil, r.startDate != startDate { r.startDate = startDate; r.nextDueDate = startDate }
            r.endDate = hasEnd ? endDate : nil
            r.account = account; r.category = category
            _ = try RecurringService.processDue(context: store.context)
            try store.save()
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
}

// MARK: - Subscriptions

@MainActor @Observable
final class SubscriptionsViewModel {
    private let store: MontraStore
    var items: [Subscription] = []
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    var active: [Subscription] { items.filter(\.isActive) }
    var monthlyTotal: Decimal { active.reduce(0) { $0 + SubscriptionCalculator.monthlyEquivalent(amount: $1.amount, cycle: $1.billingCycle) } }
    var annualTotal: Decimal { active.reduce(0) { $0 + SubscriptionCalculator.annualCost(amount: $1.amount, cycle: $1.billingCycle) } }

    func reload() {
        currencyCode = store.currencyCode
        items = ((try? store.context.fetch(FetchDescriptor<Subscription>())) ?? []).sorted { $0.nextBillingDate < $1.nextBillingDate }
    }
    func markPaid(_ s: Subscription) { SubscriptionService.markPaid(s, context: store.context); persist() }
    func toggle(_ s: Subscription) { s.isActive.toggle(); persist() }
    func delete(_ s: Subscription) { store.context.delete(s); persist() }
    private func persist() { do { try store.save() } catch { errorMessage = error.localizedDescription } }
}

@MainActor @Observable
final class SubscriptionFormViewModel {
    private let store: MontraStore
    let editing: Subscription?
    var name = ""
    var amountText = ""
    var cycle: Frequency = .monthly
    var nextBilling = Date()
    var reminderDays = 2
    var accountID: UUID?
    var categoryID: UUID?
    var errorMessage: String?
    let accounts: [Account]
    let categories: [Category]

    init(store: MontraStore, editing: Subscription? = nil) {
        self.store = store; self.editing = editing
        accounts = fetchAccounts(store); categories = fetchCategories(store, kind: .expense)
        if let s = editing {
            name = s.name; amountText = Money.editableString(s.amount); cycle = s.billingCycle
            nextBilling = s.nextBillingDate; reminderDays = s.reminderDaysBefore
            accountID = s.account?.id; categoryID = s.category?.id
        }
    }
    var currencyCode: String { store.currencyCode }

    func save() -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        guard let amount = Money.parseField(amountText, positive: true) else { errorMessage = ValidationError.invalidAmount.localizedDescription; return false }
        do {
            let s: Subscription
            if let e = editing { s = e } else {
                s = Subscription(name: n, amount: amount, billingCycleRaw: cycle.rawValue, nextBillingDate: nextBilling, reminderDaysBefore: reminderDays)
                store.context.insert(s)
            }
            s.name = n; s.amount = amount; s.billingCycle = cycle; s.nextBillingDate = nextBilling
            s.reminderDaysBefore = reminderDays
            s.account = accounts.first { $0.id == accountID }
            s.category = categories.first { $0.id == categoryID }
            try store.save()
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
}

// MARK: - Loans

struct LoanRow: Identifiable {
    let loan: Loan
    let outstanding: Decimal
    let paid: Int
    var id: UUID { loan.id }
    var nextDue: EMI? { loan.emis.filter { !$0.isPaid }.min { $0.dueDate < $1.dueDate } }
}

@MainActor @Observable
final class LoansViewModel {
    private let store: MontraStore
    var rows: [LoanRow] = []
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    func reload() {
        currencyCode = store.currencyCode
        let loans = ((try? store.context.fetch(FetchDescriptor<Loan>())) ?? []).sorted { $0.startDate < $1.startDate }
        rows = loans.map { LoanRow(loan: $0, outstanding: LoanService.outstandingPrincipal($0), paid: $0.emis.filter(\.isPaid).count) }
    }
    func delete(_ loan: Loan) { store.context.delete(loan); do { try store.save() } catch { errorMessage = error.localizedDescription } }
}

@MainActor @Observable
final class LoanFormViewModel {
    private let store: MontraStore
    var name = ""
    var lender = ""
    var principalText = ""
    var rateText = ""
    var monthsText = ""
    var firstDue = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
    var accountID: UUID?
    var errorMessage: String?
    let accounts: [Account]

    init(store: MontraStore) { self.store = store; accounts = fetchAccounts(store); accountID = accounts.first?.id }
    var currencyCode: String { store.currencyCode }

    private var principal: Decimal? { Money.parseField(principalText, positive: true) }
    private var rate: Decimal? { rateText.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : Money.parseField(rateText, scale: 4).flatMap { $0 >= 0 && $0 <= 100 ? $0 : nil } }
    private var months: Int? { Int(monthsText.trimmingCharacters(in: .whitespaces)).flatMap { (1...600).contains($0) ? $0 : nil } }

    /// Live preview of the monthly instalment.
    var previewEMI: Decimal? {
        guard let p = principal, let r = rate, let m = months else { return nil }
        return LoanCalculator.emi(principal: p, annualRatePercent: r, months: m)
    }
    var previewInterest: Decimal? {
        guard let p = principal, let r = rate, let m = months else { return nil }
        return LoanCalculator.totalInterest(LoanCalculator.schedule(principal: p, annualRatePercent: r, months: m, firstDue: firstDue))
    }

    func save() -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        guard let p = principal else { errorMessage = "Enter a loan amount greater than zero."; return false }
        guard let r = rate else { errorMessage = "Interest rate must be between 0 and 100 (max 4 decimals)."; return false }
        guard let m = months else { errorMessage = "Tenure must be 1–600 months."; return false }
        _ = LoanService.create(name: n, lender: lender, principal: p, annualRatePercent: r, months: m, firstDue: firstDue,
                               account: accounts.first { $0.id == accountID }, context: store.context)
        do { try store.save(); return true } catch { errorMessage = error.localizedDescription; return false }
    }
}

@MainActor @Observable
final class LoanDetailViewModel {
    private let store: MontraStore
    let loan: Loan
    var payFromID: UUID?
    var errorMessage: String?
    let accounts: [Account]
    init(store: MontraStore, loan: Loan) {
        self.store = store; self.loan = loan; accounts = fetchAccounts(store); payFromID = loan.account?.id ?? accounts.first?.id
    }
    var currencyCode: String { store.currencyCode }
    var emis: [EMI] { loan.emis.sorted { $0.installmentNumber < $1.installmentNumber } }
    var outstanding: Decimal { LoanService.outstandingPrincipal(loan) }

    func pay(_ emi: EMI) {
        guard let account = accounts.first(where: { $0.id == payFromID }) else { errorMessage = ValidationError.missingAccount.localizedDescription; return }
        LoanService.markPaid(emi, from: account, context: store.context)
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }
    func undo(_ emi: EMI) {
        do { try LoanService.undoPaid(emi, context: store.context); try store.save() } catch { errorMessage = error.localizedDescription }
    }
}

// MARK: - Credit cards

struct CardRow: Identifiable {
    let card: CreditCard
    let owed: Decimal
    let utilization: Decimal
    let available: Decimal
    let nextStatement: Date
    let nextDue: Date
    var id: UUID { card.id }
}

@MainActor @Observable
final class CardsViewModel {
    private let store: MontraStore
    var rows: [CardRow] = []
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    func reload(now: Date = Date()) {
        currencyCode = store.currencyCode
        let cards = (try? store.context.fetch(FetchDescriptor<CreditCard>())) ?? []
        let accounts = (try? store.context.fetch(FetchDescriptor<Account>())) ?? []
        let txs = ((try? store.context.fetch(FetchDescriptor<Transaction>())) ?? []).map(\.value)
        let balances = FinanceCalculator.balances(openings: Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.openingBalance) }), transactions: txs)
        rows = cards.map { c in
            let bal = c.account.flatMap { balances[$0.id] } ?? 0
            let owed = max(-bal, 0)
            return CardRow(card: c, owed: owed,
                           utilization: CreditCardCalculator.utilization(owed: owed, limit: c.creditLimit),
                           available: CreditCardCalculator.available(owed: owed, limit: c.creditLimit),
                           nextStatement: CreditCardCalculator.nextOccurrence(ofDay: c.statementDay, onOrAfter: now),
                           nextDue: CreditCardCalculator.nextOccurrence(ofDay: c.dueDay, onOrAfter: now))
        }.sorted { $0.card.name < $1.card.name }
    }
    func delete(_ c: CreditCard) { store.context.delete(c); do { try store.save() } catch { errorMessage = error.localizedDescription } }
}

@MainActor @Observable
final class CardFormViewModel {
    private let store: MontraStore
    let editing: CreditCard?
    var name = ""
    var limitText = ""
    var owedText = ""
    var statementDay = 1
    var dueDay = 20
    var rateText = ""
    var errorMessage: String?
    init(store: MontraStore, editing: CreditCard? = nil) {
        self.store = store; self.editing = editing
        if let c = editing {
            name = c.name; limitText = Money.editableString(c.creditLimit); statementDay = c.statementDay; dueDay = c.dueDay
            rateText = Money.editableString(c.annualInterestRate)
        }
    }
    var currencyCode: String { store.currencyCode }

    func save() -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        guard let limit = Money.parseField(limitText, positive: true) else { errorMessage = "Enter a credit limit greater than zero."; return false }
        let rate = rateText.trimmingCharacters(in: .whitespaces).isEmpty ? Decimal(0) : Money.parseField(rateText, scale: 4)
        guard let rate, rate >= 0, rate <= 100 else { errorMessage = "Interest rate must be between 0 and 100."; return false }
        var owed: Decimal = 0
        if editing == nil, !owedText.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let o = Money.parseField(owedText), o >= 0 else { errorMessage = "Enter the amount currently owed (0 or more)."; return false }
            owed = o
        }
        do {
            if let c = editing {
                c.name = n; c.creditLimit = limit; c.statementDay = statementDay; c.dueDay = dueDay; c.annualInterestRate = rate
                c.account?.name = n
            } else {
                // A card is backed by its own account; money owed shows as a negative balance.
                let account = Account(name: n, type: .creditCard, openingBalance: -owed, currencyCode: store.currencyCode,
                                      colorHex: "#5E5CE6", sortOrder: (try? store.context.fetchCount(FetchDescriptor<Account>())) ?? 0)
                store.context.insert(account)
                let card = CreditCard(name: n, creditLimit: limit, statementDay: statementDay, dueDay: dueDay, annualInterestRate: rate)
                store.context.insert(card)
                card.account = account
            }
            try store.save()
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
}

// MARK: - Savings goals

@MainActor @Observable
final class GoalsViewModel {
    private let store: MontraStore
    var goals: [SavingsGoal] = []
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    func reload() {
        currencyCode = store.currencyCode
        goals = ((try? store.context.fetch(FetchDescriptor<SavingsGoal>())) ?? []).sorted { $0.name < $1.name }
    }
    func progress(_ g: SavingsGoal) -> GoalProgress { SavingsGoalCalculator.progress(target: g.targetAmount, saved: g.savedAmount) }
    func monthlyNeeded(_ g: SavingsGoal, now: Date = Date()) -> Decimal? {
        guard let d = g.targetDate else { return nil }
        return SavingsGoalCalculator.requiredMonthly(remaining: progress(g).remaining, now: now, targetDate: d)
    }
    /// Adds (positive) or withdraws (negative) money; saved amount never goes below zero.
    func contribute(_ g: SavingsGoal, amountText: String, withdraw: Bool) -> Bool {
        guard let a = Money.parseField(amountText, positive: true) else { errorMessage = ValidationError.invalidAmount.localizedDescription; return false }
        if withdraw && a > g.savedAmount { errorMessage = "You can't withdraw more than is saved."; return false }
        g.savedAmount += withdraw ? -a : a
        g.isCompleted = g.savedAmount >= g.targetAmount
        do { try store.save(); return true } catch { errorMessage = error.localizedDescription; return false }
    }
    func delete(_ g: SavingsGoal) { store.context.delete(g); do { try store.save() } catch { errorMessage = error.localizedDescription } }
}

@MainActor @Observable
final class GoalFormViewModel {
    private let store: MontraStore
    let editing: SavingsGoal?
    var name = ""
    var targetText = ""
    var savedText = ""
    var hasDate = false
    var targetDate = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    var colorHex = "#34C759"
    var errorMessage: String?
    init(store: MontraStore, editing: SavingsGoal? = nil) {
        self.store = store; self.editing = editing
        if let g = editing {
            name = g.name; targetText = Money.editableString(g.targetAmount); savedText = Money.editableString(g.savedAmount)
            colorHex = g.colorHex; if let d = g.targetDate { hasDate = true; targetDate = d }
        }
    }
    var currencyCode: String { store.currencyCode }

    func save() -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        guard let target = Money.parseField(targetText, positive: true) else { errorMessage = "Enter a target amount greater than zero."; return false }
        let saved = savedText.trimmingCharacters(in: .whitespaces).isEmpty ? Decimal(0) : Money.parseField(savedText)
        guard let saved, saved >= 0 else { errorMessage = "Saved amount must be 0 or more."; return false }
        let g: SavingsGoal
        if let e = editing { g = e } else { g = SavingsGoal(name: n, targetAmount: target); store.context.insert(g) }
        g.name = n; g.targetAmount = target; g.savedAmount = saved; g.colorHex = colorHex
        g.targetDate = hasDate ? targetDate : nil
        g.isCompleted = saved >= target
        do { try store.save(); return true } catch { errorMessage = error.localizedDescription; return false }
    }
}

// MARK: - Net worth

@MainActor @Observable
final class NetWorthViewModel {
    private let store: MontraStore
    var netWorth = NetWorth()
    var assets: [Asset] = []
    var liabilities: [Liability] = []
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    func reload() {
        currencyCode = store.currencyCode
        let accounts = ((try? store.context.fetch(FetchDescriptor<Account>())) ?? []).filter { !$0.isArchived && $0.includeInNetWorth }
        let txs = ((try? store.context.fetch(FetchDescriptor<Transaction>())) ?? []).map(\.value)
        let balances = FinanceCalculator.balances(openings: Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.openingBalance) }), transactions: txs)
        assets = ((try? store.context.fetch(FetchDescriptor<Asset>())) ?? []).sorted { $0.name < $1.name }
        liabilities = ((try? store.context.fetch(FetchDescriptor<Liability>())) ?? []).sorted { $0.name < $1.name }
        let loans = ((try? store.context.fetch(FetchDescriptor<Loan>())) ?? []).reduce(Decimal(0)) { $0 + LoanService.outstandingPrincipal($1) }
        netWorth = NetWorthCalculator.compute(accountBalances: Array(balances.values), assetValues: assets.map(\.currentValue),
                                              liabilityValues: liabilities.map(\.outstandingAmount), loanOutstanding: loans)
    }
    func delete(_ a: Asset) { store.context.delete(a); persist() }
    func delete(_ l: Liability) { store.context.delete(l); persist() }
    private func persist() { do { try store.save() } catch { errorMessage = error.localizedDescription } }
}

@MainActor @Observable
final class AssetFormViewModel {
    private let store: MontraStore
    let editing: Asset?
    var name = ""
    var type: AssetType = .investment
    var valueText = ""
    var costText = ""
    var notes = ""
    var errorMessage: String?
    init(store: MontraStore, editing: Asset? = nil) {
        self.store = store; self.editing = editing
        if let a = editing { name = a.name; type = a.type; valueText = Money.editableString(a.currentValue); costText = Money.editableString(a.purchaseValue); notes = a.notes }
    }
    var currencyCode: String { store.currencyCode }
    func save() -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        guard let v = Money.parseField(valueText), v >= 0 else { errorMessage = "Enter the current value (0 or more)."; return false }
        let c = costText.trimmingCharacters(in: .whitespaces).isEmpty ? Decimal(0) : Money.parseField(costText)
        guard let c, c >= 0 else { errorMessage = "Cost must be 0 or more."; return false }
        let a: Asset
        if let e = editing { a = e } else { a = Asset(name: n, currentValue: v); store.context.insert(a) }
        a.name = n; a.type = type; a.currentValue = v; a.purchaseValue = c; a.notes = notes; a.updatedAt = Date()
        do { try store.save(); return true } catch { errorMessage = error.localizedDescription; return false }
    }
}

@MainActor @Observable
final class LiabilityFormViewModel {
    private let store: MontraStore
    let editing: Liability?
    var name = ""
    var type: LiabilityType = .other
    var amountText = ""
    var rateText = ""
    var errorMessage: String?
    init(store: MontraStore, editing: Liability? = nil) {
        self.store = store; self.editing = editing
        if let l = editing { name = l.name; type = l.type; amountText = Money.editableString(l.outstandingAmount); rateText = Money.editableString(l.annualInterestRate) }
    }
    var currencyCode: String { store.currencyCode }
    func save() -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        guard let a = Money.parseField(amountText, positive: true) else { errorMessage = "Enter the amount owed."; return false }
        let r = rateText.trimmingCharacters(in: .whitespaces).isEmpty ? Decimal(0) : Money.parseField(rateText, scale: 4)
        guard let r, r >= 0, r <= 100 else { errorMessage = "Interest rate must be between 0 and 100."; return false }
        let l: Liability
        if let e = editing { l = e } else { l = Liability(name: n, outstandingAmount: a); store.context.insert(l) }
        l.name = n; l.type = type; l.outstandingAmount = a; l.annualInterestRate = r
        do { try store.save(); return true } catch { errorMessage = error.localizedDescription; return false }
    }
}

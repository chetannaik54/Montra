import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class InsightsViewModel {
    private let store: MontraStore
    var report: IntelligenceReport?
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    func reload(now: Date = Date()) {
        currencyCode = store.currencyCode
        do { report = try IntelligenceService.report(context: store.context, now: now, currencyCode: currencyCode) }
        catch { errorMessage = error.localizedDescription }
    }
}

@MainActor @Observable
final class ForecastViewModel {
    private let store: MontraStore
    var days = 60
    var forecast: CashFlowForecast?
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    func reload(now: Date = Date()) {
        currencyCode = store.currencyCode
        do { forecast = try IntelligenceService.forecast(context: store.context, days: days, now: now) }
        catch { errorMessage = error.localizedDescription }
    }
}

@MainActor @Observable
final class InvestmentsViewModel {
    private let store: MontraStore
    var summary = PortfolioCalculator.summary([])
    var allocation: [(type: AssetType, value: Decimal, weight: Decimal)] = []
    var assets: [Asset] = []
    var currencyCode = "USD"
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }

    static let investable: Set<AssetType> = [.investment, .gold]

    func reload() {
        currencyCode = store.currencyCode
        assets = ((try? store.context.fetch(FetchDescriptor<Asset>())) ?? []).filter { Self.investable.contains($0.type) }.sorted { $0.name < $1.name }
        let inputs = assets.map { HoldingInput(name: $0.name, type: $0.type, currentValue: $0.currentValue, cost: $0.purchaseValue) }
        summary = PortfolioCalculator.summary(inputs)
        allocation = PortfolioCalculator.allocationByType(inputs)
    }
    func delete(_ a: Asset) { store.context.delete(a); do { try store.save() } catch { errorMessage = error.localizedDescription } }
}

@MainActor @Observable
final class QuickAddViewModel {
    private let store: MontraStore
    var text = "" { didSet { parseNow() } }
    private(set) var parsed: ParsedTransaction?
    var accountID: UUID?
    var errorMessage: String?
    let accounts: [Account]
    private let categories: [Category]
    var now = Date()

    init(store: MontraStore) {
        self.store = store
        accounts = ((try? store.context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []).filter { !$0.isArchived }
        categories = (try? store.context.fetch(FetchDescriptor<Category>())) ?? []
        accountID = accounts.first?.id
    }
    var currencyCode: String { store.currencyCode }

    func parseNow() {
        let ctx = ParseContext(accounts: accounts.map { NamedRef(id: $0.id, name: $0.name) },
                               categories: categories.map { c in CategoryRef(id: c.id, name: c.name, kind: c.kind,
                                    subcategories: c.subcategories.map { NamedRef(id: $0.id, name: $0.name) }) },
                               now: now)
        parsed = NaturalLanguageParser.parse(text, context: ctx)
        if let id = parsed?.accountID { accountID = id }
    }

    var categoryName: String? { parsed?.categoryID.flatMap { id in categories.first { $0.id == id }?.name } }
    var subcategoryName: String? {
        guard let sid = parsed?.subcategoryID else { return nil }
        return categories.flatMap(\.subcategories).first { $0.id == sid }?.name
    }
    var destinationName: String? { parsed?.destinationAccountID.flatMap { id in accounts.first { $0.id == id }?.name } }

    /// Saves through the same validated path as the manual form.
    func save() -> Bool {
        guard let p = parsed else { errorMessage = "Type something like “spent 12.50 on coffee at Starbucks”."; return false }
        let form = TransactionFormViewModel(store: store, defaultAccountID: accountID)
        form.kind = p.kind
        form.amountText = Money.canonicalString(p.amount)
        form.date = p.date
        form.accountID = p.kind == .transfer ? (p.accountID ?? accountID) : accountID
        form.destinationID = p.destinationAccountID
        form.categoryID = p.categoryID
        form.subcategoryID = p.subcategoryID
        form.payee = p.payee
        form.note = p.note
        if form.save() { return true }
        errorMessage = form.errorMessage
        return false
    }
}

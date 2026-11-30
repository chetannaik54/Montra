import XCTest
import SwiftData
@testable import Montra

/// `Category` is also declared by an Apple framework visible to the test target; pin ours.
typealias Category = Montra.Category

@MainActor
func makeStore() throws -> MontraStore {
    let store = MontraStore(container: try StoreBootstrap.makeContainer(inMemory: true))
    try store.bootstrap()
    return store
}

extension MontraStore {
    @discardableResult
    func addAccount(_ name: String, opening: Decimal = 0) -> Account {
        let a = Account(name: name, type: .bank, openingBalance: opening, currencyCode: "USD")
        context.insert(a)
        return a
    }
    func category(_ name: String) -> Category? {
        (try? context.fetch(FetchDescriptor<Category>()))?.first { $0.name == name }
    }
    @discardableResult
    func addTx(_ kind: TransactionKind, _ amount: String, account: Account, to dest: Account? = nil,
               category: Category? = nil, date: Date = Date()) -> Transaction {
        let t = Transaction(kind: kind, amount: Decimal(string: amount)!, date: date)
        context.insert(t)
        t.account = account; t.destinationAccount = dest; t.category = category
        return t
    }
    func count<T: PersistentModel>(_ type: T.Type) -> Int {
        (try? context.fetchCount(FetchDescriptor<T>())) ?? -1
    }
}

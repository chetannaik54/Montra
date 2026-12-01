import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class AccountsViewModel {
    private let store: MontraStore
    var rows: [AccountRow] = []
    var currencyCode = "USD"
    var errorMessage: String?

    init(store: MontraStore) { self.store = store }

    var total: Decimal { rows.filter { !$0.account.isArchived && $0.account.includeInNetWorth }.reduce(0) { $0 + $1.balance } }

    func reload() {
        do {
            currencyCode = store.currencyCode
            let accounts = try store.context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]))
            let transactions = try store.context.fetch(FetchDescriptor<Transaction>())
            rows = Snapshots.accountRows(accounts, transactions: transactions)
        } catch { errorMessage = error.localizedDescription }
    }

    func delete(_ account: Account) {
        AccountService.delete(account, context: store.context)
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }

    func toggleArchive(_ account: Account) {
        account.isArchived.toggle()
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }
}

@MainActor
@Observable
final class AccountFormViewModel {
    private let store: MontraStore
    let editing: Account?
    var name = ""
    var type: AccountType = .bank
    var balanceText = ""
    var colorHex = "#0A84FF"
    var includeInNetWorth = true
    var last4 = ""
    var errorMessage: String?

    init(store: MontraStore, editing: Account? = nil) {
        self.store = store
        self.editing = editing
        if let a = editing {
            name = a.name; type = a.type; colorHex = a.colorHex
            includeInNetWorth = a.includeInNetWorth
            last4 = a.last4
            balanceText = Money.editableString(a.openingBalance)
        }
    }

    var currencyCode: String { store.currencyCode }

    /// Returns true when saved.
    func save() -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { errorMessage = ValidationError.emptyName.localizedDescription; return false }
        let digits = last4.trimmingCharacters(in: .whitespaces)
        guard digits.isEmpty || (digits.count >= 3 && digits.count <= 4 && digits.allSatisfy(\.isNumber)) else {
            errorMessage = "Last digits must be 3 or 4 numbers (used to match bank SMS)."; return false
        }
        let opening: Decimal
        if balanceText.trimmingCharacters(in: .whitespaces).isEmpty {
            opening = 0
        } else if let parsed = Money.parse(balanceText) ?? Money.fromCanonical(balanceText).flatMap({ Money.rounded($0) == $0 ? $0 : nil }) {
            opening = parsed
        } else {
            errorMessage = "Enter a valid opening balance (max 2 decimal places)."
            return false
        }
        do {
            let existing = try store.context.fetch(FetchDescriptor<Account>())
            if existing.contains(where: { $0.id != editing?.id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                errorMessage = ValidationError.duplicateName.localizedDescription
                return false
            }
            if let a = editing {
                a.name = trimmed; a.type = type; a.openingBalance = opening
                a.colorHex = colorHex; a.includeInNetWorth = includeInNetWorth; a.last4 = digits
                if a.iconName == a.type.defaultIcon || AccountType.allCases.map(\.defaultIcon).contains(a.iconName) {
                    a.iconName = type.defaultIcon
                }
            } else {
                let account = Account(name: trimmed, type: type, openingBalance: opening,
                                      currencyCode: store.currencyCode, colorHex: colorHex,
                                      includeInNetWorth: includeInNetWorth, sortOrder: existing.count)
                account.last4 = digits
                store.context.insert(account)
            }
            try store.save()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

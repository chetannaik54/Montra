import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class SMSImportViewModel {
    private let store: MontraStore
    var pending: [SMSImport] = []
    var importedCount = 0
    var autoImport = true { didSet { if autoImport != oldValue, !loading { saveAutoImport() } } }
    var pasteText = ""
    var lastOutcome: String?
    var currencyCode = "USD"
    var errorMessage: String?
    private var loading = false
    private(set) var accounts: [Account] = []
    private(set) var categories: [Category] = []

    init(store: MontraStore) { self.store = store }

    func reload() {
        loading = true
        currencyCode = store.currencyCode
        autoImport = store.settings().autoImportSMS
        let all = (try? store.context.fetch(FetchDescriptor<SMSImport>())) ?? []
        pending = all.filter { $0.status == .pending }.sorted { $0.receivedAt > $1.receivedAt }
        importedCount = all.filter { $0.status == .imported }.count
        accounts = ((try? store.context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []).filter { !$0.isArchived }
        categories = (try? store.context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        loading = false
    }

    private func saveAutoImport() {
        store.settings().autoImportSMS = autoImport
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }

    func importPasted() {
        do {
            lastOutcome = try SMSImportService.process(pasteText, store: store).message
            pasteText = ""
        } catch { errorMessage = error.localizedDescription }
    }

    func approve(_ item: SMSImport, accountID: UUID?, categoryID: UUID?, subcategoryID: UUID?) -> Bool {
        guard let accountID else { errorMessage = ValidationError.missingAccount.localizedDescription; return false }
        do { try SMSImportService.approve(item, accountID: accountID, categoryID: categoryID, subcategoryID: subcategoryID, store: store); return true }
        catch { errorMessage = error.localizedDescription; return false }
    }

    func dismiss(_ item: SMSImport) {
        do { try SMSImportService.dismiss(item, store: store) } catch { errorMessage = error.localizedDescription }
    }

    func categories(for kind: TransactionKind) -> [Category] { categories.filter { $0.kind.transactionKind == kind } }
}

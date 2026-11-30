import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class SettingsViewModel {
    private let store: MontraStore
    var currencyCode = "USD" {
        didSet {
            guard currencyCode != oldValue, !loading else { return }
            store.settings().currencyCode = currencyCode
            persist()
        }
    }
    var lastBackup: Date?
    var issues: [IntegrityIssue] = []
    var integrityChecked = false
    var message: String?
    var errorMessage: String?
    private var loading = false

    init(store: MontraStore) { self.store = store }

    func reload() {
        loading = true
        let s = store.settings()
        currencyCode = s.currencyCode
        lastBackup = s.lastBackupDate
        loading = false
    }

    private func persist() {
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }

    func runIntegrityCheck() {
        do {
            issues = try IntegrityService.check(context: store.context)
            integrityChecked = true
            store.settings().lastIntegrityCheck = Date()
            persist()
        } catch { errorMessage = error.localizedDescription }
    }

    func repair() {
        do {
            let n = try IntegrityService.repair(context: store.context)
            message = "Repaired \(n) item\(n == 1 ? "" : "s")."
            try store.save()
            runIntegrityCheck()
        } catch { errorMessage = error.localizedDescription }
    }

    func makeBackup(passphrase: String) -> BackupDocument? {
        do {
            let data = try BackupService.export(context: store.context, currencyCode: store.currencyCode, passphrase: passphrase)
            store.settings().lastBackupDate = Date()
            persist()
            lastBackup = Date()
            return BackupDocument(data: data)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func restore(from data: Data, passphrase: String) {
        do {
            try BackupService.restore(data, passphrase: passphrase, context: store.context)
            try store.save()
            reload()
            message = "Backup restored."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func eraseAll() {
        do { try store.eraseAll(); reload(); message = "All data erased." }
        catch { errorMessage = error.localizedDescription }
    }
}

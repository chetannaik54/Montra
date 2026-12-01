import Foundation
import SwiftData

/// Singleton row (enforced by IntegrityService).
@Model
final class FinancialSettings {
    var currencyCode: String
    var defaultsSeeded: Bool
    var hasCompletedOnboarding: Bool = false
    /// Save confident SMS imports immediately instead of sending them to the review inbox.
    var autoImportSMS: Bool = true
    var dataVersion: Int
    var lastBackupDate: Date?
    var lastIntegrityCheck: Date?
    var createdAt: Date

    init(currencyCode: String = Locale.current.currency?.identifier ?? "USD") {
        self.currencyCode = currencyCode
        self.defaultsSeeded = false
        self.dataVersion = MontraSchemaV1.dataVersion
        self.createdAt = Date()
    }
}

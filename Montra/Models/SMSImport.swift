import Foundation
import SwiftData

/// One handled bank-SMS message. Doubles as the review inbox (status = pending) and as the
/// de-duplication ledger (fingerprint). `rawText` is erased as soon as the item is resolved.
@Model
final class SMSImport {
    enum Status: String { case pending, imported, dismissed }

    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var fingerprint: String
    var statusRaw: String
    var rawText: String
    var receivedAt: Date
    var kindRaw: String
    var amount: Decimal
    var date: Date
    var merchant: String
    var accountHint: String
    var reason: String
    var suggestedAccountID: UUID?
    var suggestedCategoryID: UUID?
    var suggestedSubcategoryID: UUID?
    var transactionID: UUID?

    var status: Status {
        get { Status(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }
    var kind: TransactionKind { TransactionKind(rawValue: kindRaw) ?? .expense }

    init(id: UUID = UUID(), fingerprint: String, status: Status, rawText: String, receivedAt: Date, kind: TransactionKind,
         amount: Decimal, date: Date, merchant: String, accountHint: String, reason: String) {
        self.id = id; self.fingerprint = fingerprint; self.statusRaw = status.rawValue; self.rawText = rawText
        self.receivedAt = receivedAt; self.kindRaw = kind.rawValue; self.amount = amount; self.date = date
        self.merchant = merchant; self.accountHint = accountHint; self.reason = reason
    }
}

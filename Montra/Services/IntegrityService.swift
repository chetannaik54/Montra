import Foundation
import SwiftData

struct IntegrityIssue: Identifiable, Equatable {
    enum Kind: String {
        case missingAccount, invalidTransfer, nonPositiveAmount
        case subcategoryMismatch, categoryKindMismatch, duplicateSettings
        case unexpectedDestination
    }
    let id = UUID()
    let kind: Kind
    let message: String
    let transactionID: UUID?
    /// Repairable automatically without losing user-entered financial amounts.
    var isRepairable: Bool {
        switch kind {
        case .subcategoryMismatch, .categoryKindMismatch, .duplicateSettings, .unexpectedDestination: return true
        case .missingAccount, .invalidTransfer, .nonPositiveAmount: return false
        }
    }
    static func == (l: IntegrityIssue, r: IntegrityIssue) -> Bool { l.kind == r.kind && l.transactionID == r.transactionID && l.message == r.message }
}

enum IntegrityService {
    @MainActor
    static func check(context: ModelContext) throws -> [IntegrityIssue] {
        var issues: [IntegrityIssue] = []
        let transactions = try context.fetch(FetchDescriptor<Transaction>())
        for t in transactions {
            let label = "\(t.kind.title) of \(t.amount) on \(t.date.formatted(date: .abbreviated, time: .omitted))"
            if t.amount <= 0 {
                issues.append(.init(kind: .nonPositiveAmount, message: "\(label): amount must be positive.", transactionID: t.id))
            }
            if t.account == nil {
                issues.append(.init(kind: .missingAccount, message: "\(label): no account.", transactionID: t.id))
            }
            switch t.kind {
            case .transfer:
                if t.destinationAccount == nil || t.destinationAccount?.id == t.account?.id {
                    issues.append(.init(kind: .invalidTransfer, message: "\(label): transfer needs a different destination account.", transactionID: t.id))
                }
            default:
                if t.destinationAccount != nil {
                    issues.append(.init(kind: .unexpectedDestination, message: "\(label): destination account set on a non-transfer.", transactionID: t.id))
                }
            }
            if let sub = t.subcategory, sub.category?.id != t.category?.id {
                issues.append(.init(kind: .subcategoryMismatch, message: "\(label): subcategory does not belong to its category.", transactionID: t.id))
            }
            if let c = t.category, t.kind != .transfer, c.kind.transactionKind != t.kind {
                issues.append(.init(kind: .categoryKindMismatch, message: "\(label): category type does not match.", transactionID: t.id))
            }
        }
        let settings = try context.fetch(FetchDescriptor<FinancialSettings>())
        if settings.count > 1 {
            issues.append(.init(kind: .duplicateSettings, message: "Duplicate settings rows.", transactionID: nil))
        }
        return issues
    }

    /// Fixes everything that can be fixed without discarding amounts. Returns number repaired.
    @MainActor
    @discardableResult
    static func repair(context: ModelContext) throws -> Int {
        var fixed = 0
        for t in try context.fetch(FetchDescriptor<Transaction>()) {
            if t.kind != .transfer, t.destinationAccount != nil { t.destinationAccount = nil; fixed += 1 }
            if let sub = t.subcategory, sub.category?.id != t.category?.id { t.subcategory = nil; fixed += 1 }
            if let c = t.category, t.kind != .transfer, c.kind.transactionKind != t.kind {
                t.category = nil; t.subcategory = nil; fixed += 1
            }
        }
        let settings = try context.fetch(FetchDescriptor<FinancialSettings>())
        if settings.count > 1 {
            for extra in settings.dropFirst() { context.delete(extra); fixed += 1 }
        }
        if fixed > 0 { try context.save() }
        return fixed
    }
}

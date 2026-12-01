import Foundation
import SwiftData

/// Schema V1. When a model changes, copy the V1 model types into a frozen
/// namespace, add `MontraSchemaV2`, and append a `MigrationStage`
/// (lightweight or custom) to `MontraMigrationPlan.stages`.
enum MontraSchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static let dataVersion = 1
    static var models: [any PersistentModel.Type] {
        [Transaction.self, Account.self, Category.self, Subcategory.self, Budget.self,
         RecurringTransaction.self, Subscription.self, Loan.self, EMI.self,
         CreditCard.self, SavingsGoal.self, Asset.self, Liability.self,
         FinancialSettings.self, SMSImport.self]
    }
}

enum MontraMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [MontraSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

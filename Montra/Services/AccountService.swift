import Foundation
import SwiftData

enum AccountService {
    /// Deletes an account together with its transactions AND any transfers from other
    /// accounts into it (which would otherwise be left without a destination).
    @MainActor
    static func delete(_ account: Account, context: ModelContext) {
        for t in account.incomingTransfers { context.delete(t) }
        context.delete(account)   // cascade removes outgoing/own transactions
    }
}

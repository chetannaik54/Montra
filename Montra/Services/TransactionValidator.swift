import Foundation

enum ValidationError: LocalizedError, Equatable {
    case invalidAmount, missingAccount, missingDestination, sameAccount
    case categoryKindMismatch, emptyName, duplicateName, invalidBudget
    case message(String)

    var errorDescription: String? {
        switch self {
        case .invalidAmount: return "Enter an amount greater than zero with at most 2 decimal places."
        case .missingAccount: return "Choose an account."
        case .missingDestination: return "Choose a destination account for the transfer."
        case .sameAccount: return "Source and destination accounts must be different."
        case .categoryKindMismatch: return "The category doesn't match the transaction type."
        case .emptyName: return "Enter a name."
        case .duplicateName: return "That name is already in use."
        case .invalidBudget: return "Enter a budget amount greater than zero."
        case .message(let m): return m
        }
    }
}

enum TransactionValidator {
    static func validate(kind: TransactionKind, amount: Decimal?, accountID: UUID?, destinationID: UUID?,
                         categoryKind: CategoryKind?) throws -> Decimal {
        guard let amount, amount > 0 else { throw ValidationError.invalidAmount }
        guard accountID != nil else { throw ValidationError.missingAccount }
        if kind == .transfer {
            guard let destinationID else { throw ValidationError.missingDestination }
            guard destinationID != accountID else { throw ValidationError.sameAccount }
        } else if let categoryKind, categoryKind.transactionKind != kind {
            throw ValidationError.categoryKindMismatch
        }
        return amount
    }
}

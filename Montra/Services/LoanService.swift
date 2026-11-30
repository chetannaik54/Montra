import Foundation
import SwiftData

enum LoanService {
    @MainActor
    static func create(name: String, lender: String, principal: Decimal, annualRatePercent: Decimal,
                       months: Int, firstDue: Date, account: Account?, context: ModelContext,
                       calendar: Calendar = .current) -> Loan {
        let loan = Loan(name: name, lender: lender, principal: principal, annualInterestRate: annualRatePercent,
                        tenureMonths: months, startDate: firstDue)
        context.insert(loan)
        loan.account = account
        for row in LoanCalculator.schedule(principal: principal, annualRatePercent: annualRatePercent,
                                           months: months, firstDue: firstDue, calendar: calendar) {
            let emi = EMI(installmentNumber: row.number, dueDate: row.dueDate, amount: row.payment,
                          principalComponent: row.principal, interestComponent: row.interest)
            context.insert(emi)
            emi.loan = loan
        }
        return loan
    }

    static func outstandingPrincipal(_ loan: Loan) -> Decimal {
        loan.emis.filter { !$0.isPaid }.reduce(0) { $0 + $1.principalComponent }
    }

    /// Records the payment as an expense on `account` and marks the EMI paid.
    @MainActor
    static func markPaid(_ emi: EMI, from account: Account, context: ModelContext, on date: Date = Date()) {
        guard !emi.isPaid else { return }
        let t = Transaction(kind: .expense, amount: emi.amount, date: date,
                            note: "EMI \(emi.installmentNumber)/\(emi.loan?.tenureMonths ?? 0)",
                            payee: emi.loan?.name ?? "Loan")
        context.insert(t)
        t.account = account
        emi.isPaid = true
        emi.paidDate = date
        emi.paymentTransactionID = t.id
        if let loan = emi.loan, loan.emis.allSatisfy(\.isPaid) { loan.isClosed = true }
    }

    @MainActor
    static func undoPaid(_ emi: EMI, context: ModelContext) throws {
        guard emi.isPaid else { return }
        if let id = emi.paymentTransactionID {
            for t in try context.fetch(FetchDescriptor<Transaction>()) where t.id == id { context.delete(t) }
        }
        emi.isPaid = false
        emi.paidDate = nil
        emi.paymentTransactionID = nil
        emi.loan?.isClosed = false
    }
}

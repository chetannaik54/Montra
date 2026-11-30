import Foundation

// MARK: - Recurrence

enum RecurrenceCalculator {
    /// Occurrence dates `d` with `notBefore <= d <= through` (and `<= endDate`), earliest first.
    static func occurrences(start: Date, frequency: Frequency, notBefore: Date, through: Date,
                            endDate: Date? = nil, limit: Int = 400, calendar: Calendar = .current) -> [Date] {
        var result: [Date] = []
        let upper = min(through, endDate ?? through)
        var k = 0
        while k < 50_000, result.count < limit {
            guard let d = frequency.date(from: start, adding: k, calendar: calendar) else { break }
            if d > upper { break }
            if d >= notBefore { result.append(d) }
            k += 1
        }
        return result
    }

    /// First occurrence strictly after `date`.
    static func next(start: Date, frequency: Frequency, after date: Date, calendar: Calendar = .current) -> Date? {
        var k = 0
        while k < 50_000 {
            guard let d = frequency.date(from: start, adding: k, calendar: calendar) else { return nil }
            if d > date { return d }
            k += 1
        }
        return nil
    }
}

// MARK: - Loans / EMI

struct Installment: Equatable {
    let number: Int
    let dueDate: Date
    let payment: Decimal
    let principal: Decimal
    let interest: Decimal
    let closingBalance: Decimal
}

enum LoanCalculator {
    /// Fixed monthly instalment, rounded to cents. 0% interest → principal / months.
    static func emi(principal: Decimal, annualRatePercent: Decimal, months: Int) -> Decimal {
        guard principal > 0, months > 0 else { return 0 }
        guard annualRatePercent > 0 else { return Money.rounded(principal / Decimal(months)) }
        let r = annualRatePercent / 1200
        let growth = pow(1 + r, months)
        return Money.rounded(principal * r * growth / (growth - 1))
    }

    /// Full amortisation schedule. Interest is rounded each month; the final instalment clears the
    /// exact remaining balance so principal components always sum to `principal`.
    static func schedule(principal: Decimal, annualRatePercent: Decimal, months: Int, firstDue: Date,
                         calendar: Calendar = .current) -> [Installment] {
        guard principal > 0, months > 0 else { return [] }
        let payment = emi(principal: principal, annualRatePercent: annualRatePercent, months: months)
        let r = max(annualRatePercent, 0) / 1200
        var balance = principal
        var rows: [Installment] = []
        for n in 1...months {
            let interest = Money.rounded(balance * r)
            var principalPart = payment - interest
            var pay = payment
            if n == months || principalPart > balance {
                principalPart = balance
                pay = principalPart + interest
            }
            balance -= principalPart
            let due = calendar.date(byAdding: .month, value: n - 1, to: firstDue) ?? firstDue
            rows.append(Installment(number: n, dueDate: due, payment: pay, principal: principalPart,
                                    interest: interest, closingBalance: balance))
        }
        return rows
    }

    static func totalInterest(_ schedule: [Installment]) -> Decimal { schedule.reduce(0) { $0 + $1.interest } }
}

// MARK: - Credit cards

enum CreditCardCalculator {
    static func utilization(owed: Decimal, limit: Decimal) -> Decimal {
        guard limit > 0 else { return owed > 0 ? 1 : 0 }
        return Money.rounded(max(owed, 0) / limit, scale: 4)
    }
    static func available(owed: Decimal, limit: Decimal) -> Decimal { limit - max(owed, 0) }

    /// Next date on/after `date` whose day-of-month is `day` (clamped to the month length).
    static func nextOccurrence(ofDay day: Int, onOrAfter date: Date, calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        for offset in 0...2 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: startOfDay),
                  let range = calendar.range(of: .day, in: .month, for: month) else { continue }
            var c = calendar.dateComponents([.year, .month], from: month)
            c.day = min(max(day, 1), range.count)
            if let candidate = calendar.date(from: c), candidate >= startOfDay { return candidate }
        }
        return startOfDay
    }
}

// MARK: - Subscriptions

enum SubscriptionCalculator {
    static func monthlyEquivalent(amount: Decimal, cycle: Frequency) -> Decimal {
        switch cycle {
        case .daily: return Money.rounded(amount * 365 / 12)
        case .weekly: return Money.rounded(amount * 52 / 12)
        case .biweekly: return Money.rounded(amount * 26 / 12)
        case .monthly: return amount
        case .quarterly: return Money.rounded(amount / 3)
        case .yearly: return Money.rounded(amount / 12)
        }
    }
    static func annualCost(amount: Decimal, cycle: Frequency) -> Decimal {
        switch cycle {
        case .daily: return amount * 365
        case .weekly: return amount * 52
        case .biweekly: return amount * 26
        case .monthly: return amount * 12
        case .quarterly: return amount * 4
        case .yearly: return amount
        }
    }
}

// MARK: - Savings goals

struct GoalProgress: Equatable {
    let fraction: Decimal      // 0...1+
    let remaining: Decimal     // never negative
    let isComplete: Bool
}

enum SavingsGoalCalculator {
    static func progress(target: Decimal, saved: Decimal) -> GoalProgress {
        let fraction = target > 0 ? Money.rounded(saved / target, scale: 4) : (saved > 0 ? 1 : 0)
        return GoalProgress(fraction: fraction, remaining: max(target - saved, 0), isComplete: saved >= target && target > 0)
    }

    /// Amount to set aside each month (rounded UP to the cent) to hit the target by `targetDate`.
    static func requiredMonthly(remaining: Decimal, now: Date, targetDate: Date, calendar: Calendar = .current) -> Decimal? {
        guard remaining > 0 else { return 0 }
        guard targetDate > now else { return nil }
        let comps = calendar.dateComponents([.month, .day], from: now, to: targetDate)
        let months = max(1, (comps.month ?? 0) + ((comps.day ?? 0) > 0 ? 1 : 0))
        var input = remaining / Decimal(months)
        var out = Decimal()
        NSDecimalRound(&out, &input, 2, .up)
        return out
    }
}

// MARK: - Net worth

struct NetWorth: Equatable {
    var accountAssets: Decimal = 0
    var otherAssets: Decimal = 0
    var accountLiabilities: Decimal = 0     // negative account balances (e.g. credit cards), as positive number
    var otherLiabilities: Decimal = 0
    var loanOutstanding: Decimal = 0
    var totalAssets: Decimal { accountAssets + otherAssets }
    var totalLiabilities: Decimal { accountLiabilities + otherLiabilities + loanOutstanding }
    var net: Decimal { totalAssets - totalLiabilities }
}

enum NetWorthCalculator {
    static func compute(accountBalances: [Decimal], assetValues: [Decimal], liabilityValues: [Decimal],
                        loanOutstanding: Decimal) -> NetWorth {
        var n = NetWorth()
        for b in accountBalances { if b >= 0 { n.accountAssets += b } else { n.accountLiabilities += -b } }
        n.otherAssets = assetValues.reduce(0, +)
        n.otherLiabilities = liabilityValues.reduce(0, +)
        n.loanOutstanding = loanOutstanding
        return n
    }
}

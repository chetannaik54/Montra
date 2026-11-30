import Foundation

struct ScheduledEvent: Equatable {
    let date: Date
    let amount: Decimal      // positive = money in, negative = money out
    let label: String
}

struct ForecastPoint: Equatable, Identifiable {
    let date: Date
    let balance: Decimal
    var id: Date { date }
}

struct CashFlowForecast: Equatable {
    let points: [ForecastPoint]
    let dailyBaseline: Decimal          // average discretionary spend per day
    let lowestBalance: Decimal
    let lowestDate: Date?
    let firstNegativeDate: Date?
    let scheduledIn: Decimal
    let scheduledOut: Decimal
    var endingBalance: Decimal { points.last?.balance ?? 0 }
}

enum CashFlowForecaster {
    /// Discretionary baseline: non-scheduled expenses over the last `lookbackDays` (or since the first
    /// transaction if shorter, minimum 7 days of history) divided by the days observed.
    static func dailyBaseline(_ txs: [TransactionValue], now: Date, lookbackDays: Int = 90, calendar: Calendar = .current) -> Decimal {
        let today = calendar.startOfDay(for: now)
        guard let from = calendar.date(byAdding: .day, value: -lookbackDays, to: today) else { return 0 }
        let relevant = txs.filter { $0.date >= from && $0.date < today.addingTimeInterval(86_400) }
        guard let first = relevant.map(\.date).min() else { return 0 }
        let observed = max(7, (calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: today).day ?? 0) + 1)
        let spend = relevant.filter { $0.kind == .expense && !$0.isScheduled }.reduce(Decimal(0)) { $0 + $1.amount }
        return Money.rounded(spend / Decimal(min(observed, lookbackDays)))
    }

    /// Projects the balance day by day for `days` days after today:
    /// balance −= baseline each day, plus scheduled events on their dates.
    static func forecast(startingBalance: Decimal, history: [TransactionValue], events: [ScheduledEvent], days: Int,
                         now: Date, calendar: Calendar = .current) -> CashFlowForecast {
        let baseline = dailyBaseline(history, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        var balance = startingBalance
        var points = [ForecastPoint(date: today, balance: balance)]
        var lowest = balance, lowestDate: Date? = today, firstNeg: Date? = balance < 0 ? today : nil
        var totalIn: Decimal = 0, totalOut: Decimal = 0
        guard days > 0 else {
            return CashFlowForecast(points: points, dailyBaseline: baseline, lowestBalance: lowest, lowestDate: lowestDate,
                                    firstNegativeDate: firstNeg, scheduledIn: 0, scheduledOut: 0)
        }
        for offset in 1...days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            balance -= baseline
            for e in events where calendar.isDate(e.date, inSameDayAs: day) {
                balance += e.amount
                if e.amount >= 0 { totalIn += e.amount } else { totalOut += -e.amount }
            }
            points.append(ForecastPoint(date: day, balance: balance))
            if balance < lowest { lowest = balance; lowestDate = day }
            if balance < 0, firstNeg == nil { firstNeg = day }
        }
        return CashFlowForecast(points: points, dailyBaseline: baseline, lowestBalance: lowest, lowestDate: lowestDate,
                                firstNegativeDate: firstNeg, scheduledIn: totalIn, scheduledOut: totalOut)
    }
}

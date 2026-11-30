import Foundation
import SwiftData

enum ExportRange: String, CaseIterable, Identifiable {
    case thisMonth, lastMonth, last3Months, thisYear, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .thisMonth: return "This Month"
        case .lastMonth: return "Last Month"
        case .last3Months: return "Last 3 Months"
        case .thisYear: return "This Year"
        case .all: return "All Time"
        }
    }
    func interval(now: Date, calendar: Calendar = .current) -> DateInterval? {
        let month = calendar.dateInterval(of: .month, for: now)
        switch self {
        case .thisMonth: return month
        case .lastMonth:
            guard let m = month, let prev = calendar.date(byAdding: .month, value: -1, to: m.start) else { return nil }
            return calendar.dateInterval(of: .month, for: prev)
        case .last3Months:
            guard let m = month, let start = calendar.date(byAdding: .month, value: -2, to: m.start) else { return nil }
            return DateInterval(start: start, end: m.end)
        case .thisYear: return calendar.dateInterval(of: .year, for: now)
        case .all: return nil
        }
    }
}

enum ExportService {
    @MainActor
    static func rows(context: ModelContext, interval: DateInterval?) throws -> [ExportRow] {
        try context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date)]))
            .filter { t in interval.map { t.date >= $0.start && t.date < $0.end } ?? true }
            .map { t in
                ExportRow(date: t.date, kind: t.kind.title, amount: t.amount, account: t.account?.name ?? "",
                          destinationAccount: t.destinationAccount?.name ?? "", category: t.category?.name ?? "",
                          subcategory: t.subcategory?.name ?? "", payee: t.payee, note: t.note)
            }
    }

    @MainActor
    static func writeCSV(context: ModelContext, range: ExportRange, now: Date = Date()) throws -> URL {
        let rows = try rows(context: context, interval: range.interval(now: now))
        return try write(Data(CSVExporter.csv(rows).utf8), name: "Montra-\(range.rawValue).csv")
    }

    @MainActor
    static func writePDF(context: ModelContext, range: ExportRange, currencyCode: String, now: Date = Date()) throws -> URL {
        let interval = range.interval(now: now)
        let rows = try rows(context: context, interval: interval)
        let income = rows.filter { $0.kind == "Income" }.reduce(Decimal(0)) { $0 + $1.amount }
        let expenseRows = rows.filter { $0.kind == "Expense" }
        let expense = expenseRows.reduce(Decimal(0)) { $0 + $1.amount }
        var byCategory: [String: Decimal] = [:]
        for r in expenseRows { byCategory[r.category.isEmpty ? "Uncategorized" : r.category, default: 0] += r.amount }
        let cats = byCategory.map { (name: $0.key, total: $0.value) }.sorted { $0.total > $1.total }
        let period = interval.map { "\($0.start.formatted(date: .abbreviated, time: .omitted)) – \($0.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted))" } ?? "All time"
        let data = PDFReportGenerator.make(PDFReportInput(title: "Montra Report", periodText: period, currencyCode: currencyCode,
                                                          income: income, expense: expense, categories: cats, transactions: rows))
        return try write(data, name: "Montra-\(range.rawValue).pdf")
    }

    private static func write(_ data: Data, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: name)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

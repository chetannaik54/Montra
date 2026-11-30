import Foundation

struct ExportRow: Equatable {
    var date: Date
    var kind: String
    var amount: Decimal
    var account: String
    var destinationAccount: String
    var category: String
    var subcategory: String
    var payee: String
    var note: String
}

enum CSVExporter {
    static let header = ["Date", "Type", "Amount", "Account", "To Account", "Category", "Subcategory", "Payee", "Note"]

    /// RFC 4180 quoting plus spreadsheet formula-injection protection: text starting with
    /// = + - @ TAB or CR is prefixed with an apostrophe so Excel/Numbers never evaluates it.
    static func escape(_ field: String) -> String {
        var f = field
        if let first = f.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) { f = "'" + f }
        if f.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            f = "\"" + f.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return f
    }

    static func csv(_ rows: [ExportRow], calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        var lines = [header.joined(separator: ",")]
        for r in rows {
            // Amount is numeric & positive, so it is written verbatim (never prefixed).
            let fields = [formatter.string(from: r.date), escape(r.kind), Money.canonicalString(r.amount),
                          escape(r.account), escape(r.destinationAccount), escape(r.category),
                          escape(r.subcategory), escape(r.payee), escape(r.note)]
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

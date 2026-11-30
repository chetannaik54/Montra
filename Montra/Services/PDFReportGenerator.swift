import UIKit

struct PDFReportInput {
    var title: String
    var periodText: String
    var currencyCode: String
    var income: Decimal
    var expense: Decimal
    var categories: [(name: String, total: Decimal)]
    var transactions: [ExportRow]
}

enum PDFReportGenerator {
    static func make(_ input: PDFReportInput) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)   // A4
        let margin: CGFloat = 40
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let titleFont = UIFont.boldSystemFont(ofSize: 22)
        let headFont = UIFont.boldSystemFont(ofSize: 13)
        let bodyFont = UIFont.systemFont(ofSize: 10)
        let df = DateFormatter(); df.dateStyle = .medium; df.timeStyle = .none

        return renderer.pdfData { ctx in
            var y: CGFloat = 0
            func newPage() { ctx.beginPage(); y = margin }
            func line(_ text: String, font: UIFont, color: UIColor = .black) {
                if y > page.height - margin - 20 { newPage() }
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                (text as NSString).draw(in: CGRect(x: margin, y: y, width: page.width - 2 * margin, height: font.lineHeight + 2), withAttributes: attrs)
                y += font.lineHeight + 4
            }
            func row(_ cols: [(String, CGFloat)], font: UIFont) {
                if y > page.height - margin - 20 { newPage() }
                var x = margin
                for (text, width) in cols {
                    (text as NSString).draw(in: CGRect(x: x, y: y, width: width - 4, height: font.lineHeight + 2),
                                            withAttributes: [.font: font])
                    x += width
                }
                y += font.lineHeight + 3
            }
            func money(_ d: Decimal) -> String { Money.format(d, currencyCode: input.currencyCode) }

            newPage()
            line(input.title, font: titleFont)
            line(input.periodText, font: bodyFont, color: .darkGray)
            y += 8
            line("Summary", font: headFont)
            line("Income: \(money(input.income))", font: bodyFont)
            line("Expenses: \(money(input.expense))", font: bodyFont)
            line("Net: \(money(input.income - input.expense))", font: bodyFont)
            y += 8
            line("Spending by category", font: headFont)
            if input.categories.isEmpty { line("No expenses in this period.", font: bodyFont) }
            for c in input.categories { row([(c.name, 300), (money(c.total), 150)], font: bodyFont) }
            y += 8
            line("Transactions", font: headFont)
            row([("Date", 70), ("Type", 55), ("Amount", 80), ("Account", 90), ("Category", 100), ("Payee/Note", 120)], font: UIFont.boldSystemFont(ofSize: 10))
            for t in input.transactions {
                row([(df.string(from: t.date), 70), (t.kind, 55), (money(t.amount), 80), (t.account, 90),
                     (t.category, 100), (t.payee.isEmpty ? t.note : t.payee, 120)], font: bodyFont)
            }
        }
    }
}

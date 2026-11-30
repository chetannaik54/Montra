import SwiftUI

struct TransactionRow: View {
    let transaction: Transaction
    let currencyCode: String

    private var title: String {
        if transaction.kind == .transfer {
            return "\(transaction.account?.name ?? "?") → \(transaction.destinationAccount?.name ?? "?")"
        }
        if !transaction.payee.isEmpty { return transaction.payee }
        return transaction.subcategory?.name ?? transaction.category?.name ?? transaction.kind.title
    }
    private var subtitle: String {
        var parts: [String] = []
        if transaction.kind != .transfer, let c = transaction.category?.name { parts.append(c) }
        if transaction.kind != .transfer, let a = transaction.account?.name { parts.append(a) }
        if !transaction.note.isEmpty { parts.append(transaction.note) }
        return parts.joined(separator: " · ")
    }
    private var signed: String {
        let text = Money.format(transaction.amount, currencyCode: currencyCode)
        switch transaction.kind {
        case .income: return "+" + text
        case .expense: return "−" + text
        case .transfer: return text
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            if transaction.kind == .transfer {
                IconBadge(systemName: "arrow.left.arrow.right", colorHex: "#0A84FF")
            } else {
                IconBadge(systemName: transaction.category?.iconName ?? "questionmark",
                          colorHex: transaction.category?.colorHex ?? "#8E8E93")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(signed).monospacedDigit()
                .foregroundStyle(Theme.amountColor(transaction.kind))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(transaction.kind.title) \(Money.format(transaction.amount, currencyCode: currencyCode)), \(transaction.date.formatted(date: .abbreviated, time: .omitted))")
    }
}

struct AccountRowView: View {
    let row: AccountRow
    let currencyCode: String
    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: row.account.iconName, colorHex: row.account.colorHex)
            VStack(alignment: .leading) {
                Text(row.account.name)
                Text(row.account.type.title + (row.account.isArchived ? " · Archived" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            MoneyText(amount: row.balance, currencyCode: currencyCode)
                .foregroundStyle(row.balance < 0 ? .red : .primary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct BudgetRowView: View {
    let row: BudgetRow
    let currencyCode: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let c = row.budget.category {
                    IconBadge(systemName: c.iconName, colorHex: c.colorHex)
                } else {
                    IconBadge(systemName: "chart.pie.fill", colorHex: "#5E5CE6")
                }
                VStack(alignment: .leading) {
                    Text(row.title)
                    Text(row.budget.period.title).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    MoneyText(amount: row.progress.spent, currencyCode: currencyCode)
                    Text("of \(Money.format(row.progress.limit, currencyCode: currencyCode))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            BudgetBar(progress: row.progress)
            Text(row.progress.remaining >= 0
                 ? "\(Money.format(row.progress.remaining, currencyCode: currencyCode)) left"
                 : "Over by \(Money.format(-row.progress.remaining, currencyCode: currencyCode))")
                .font(.caption)
                .foregroundStyle(Theme.statusColor(row.progress.status))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.title) \(row.budget.period.title) budget, spent \(Money.format(row.progress.spent, currencyCode: currencyCode)) of \(Money.format(row.progress.limit, currencyCode: currencyCode)), \(Money.percent(row.progress.fraction))")
    }
}

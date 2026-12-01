import Foundation

struct NamedRef: Equatable { let id: UUID; let name: String }
struct CategoryRef: Equatable {
    let id: UUID; let name: String; let kind: CategoryKind; let subcategories: [NamedRef]
}

struct ParseContext {
    var accounts: [NamedRef]
    var categories: [CategoryRef]
    var now: Date = Date()
    var calendar: Calendar = .current
}

struct ParsedTransaction: Equatable {
    var kind: TransactionKind
    var amount: Decimal
    var date: Date
    var accountID: UUID?
    var destinationAccountID: UUID?
    var categoryID: UUID?
    var subcategoryID: UUID?
    var payee: String
    var note: String
    /// 0...100 — how much of the sentence was understood.
    var confidence: Int
}

/// Deterministic, fully on-device parser for sentences like
/// "spent 12.50 on coffee at Starbucks yesterday", "received salary 5,000 in Bank",
/// "transfer 200 from Bank to Cash". No network, no model download.
enum NaturalLanguageParser {
    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august",
                                 "september", "october", "november", "december"]
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    private static let incomeWords = ["received", "earned", "salary", "paycheck", "paycheque", "income", "refund", "bonus",
                                      "deposited", "credited", "cashback", "dividend", "got paid", "paid me", "reimbursed"]
    private static let transferWords = ["transfer", "transferred", "moved", "move"]
    private static let expenseWords = ["spent", "paid", "bought", "purchased", "cost", "pay", "charged", "spend"]

    private static let expenseSynonyms: [(String, [String])] = [
        ("Food & Dining", ["coffee", "lunch", "dinner", "breakfast", "restaurant", "groceries", "grocery", "snack", "pizza", "burger", "meal", "cafe", "swiggy", "zomato", "blinkit", "bigbasket", "dominos"]),
        ("Transport", ["uber", "taxi", "cab", "fuel", "petrol", "gas", "bus", "metro", "train", "parking", "toll", "ola", "rapido", "irctc", "fastag"]),
        ("Housing", ["rent", "electricity", "water bill", "maintenance", "mortgage"]),
        ("Shopping", ["shopping", "clothes", "shoes", "amazon", "flipkart", "myntra", "mall"]),
        ("Health", ["doctor", "pharmacy", "medicine", "hospital", "dentist", "gym"]),
        ("Entertainment", ["movie", "netflix", "spotify", "concert", "game", "games", "hotstar", "prime video"]),
        ("Education", ["tuition", "course", "books", "school", "college"]),
        ("Travel", ["flight", "hotel", "trip", "vacation", "airbnb"]),
        ("Bills", ["bill", "internet", "phone", "recharge", "insurance"])
    ]
    private static let incomeSynonyms: [(String, [String])] = [
        ("Salary", ["salary", "paycheck", "paycheque", "wages"]),
        ("Freelance", ["freelance", "client", "invoice"]),
        ("Investments", ["dividend", "interest", "stocks", "stock"]),
        ("Gifts Received", ["gift"]),
        ("Other Income", ["refund", "bonus", "cashback"])
    ]

    // MARK: Entry point

    static func parse(_ rawText: String, context: ParseContext) -> ParsedTransaction? {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        guard let amount = extractAmount(text) else { return nil }

        // Kind
        var explicitKind = true
        let kind: TransactionKind
        if containsWord(lower, transferWords) { kind = .transfer }
        else if containsPhrase(lower, incomeWords) { kind = .income }
        else { kind = .expense; explicitKind = containsWord(lower, expenseWords) }

        // Accounts
        let found = findAccounts(lower, context.accounts)
        var accountID: UUID?, destinationID: UUID?
        if kind == .transfer {
            let from = found.first { precededBy($0.range, in: lower, words: ["from"]) }
            let to = found.first { precededBy($0.range, in: lower, words: ["to", "into"]) }
            accountID = from?.ref.id ?? found.first(where: { $0.ref.id != to?.ref.id })?.ref.id
            destinationID = to?.ref.id ?? found.first(where: { $0.ref.id != accountID })?.ref.id
            if destinationID == accountID { destinationID = nil }
        } else {
            accountID = found.first?.ref.id
        }

        // Category
        var categoryID: UUID?, subcategoryID: UUID?
        if kind != .transfer {
            let pool = context.categories.filter { $0.kind.transactionKind == kind }
            (categoryID, subcategoryID) = matchCategory(lower, pool: pool, income: kind == .income)
        }

        let date = extractDate(lower, context: context)
        let payee = kind == .transfer ? "" : extractPayee(text, accounts: context.accounts)

        var confidence = 40
        if categoryID != nil { confidence += 20 }
        if accountID != nil { confidence += 20 }
        if explicitKind { confidence += 20 }
        if kind == .transfer && destinationID == nil { confidence -= 20 }

        return ParsedTransaction(kind: kind, amount: amount, date: date, accountID: accountID, destinationAccountID: destinationID,
                                 categoryID: categoryID, subcategoryID: subcategoryID, payee: payee, note: text, confidence: confidence)
    }

    // MARK: Amount

    private static func extractAmount(_ text: String) -> Decimal? {
        let ns = text as NSString
        let regex = try! NSRegularExpression(pattern: #"([$€£₹])?\s?(\d[\d,]*(?:\.\d+)?)\s?([kK]\b)?"#)
        var plain: Decimal?
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let numRange = m.range(at: 2)
            let before = ns.substring(to: m.range.location).lowercased()
            let after = ns.substring(from: m.range.location + m.range.length).lowercased()
            let charBefore = numRange.location > 0 ? ns.substring(with: NSRange(location: numRange.location - 1, length: 1)) : ""
            let hasSymbol = m.range(at: 1).location != NSNotFound
            // skip parts of dates / ordinals / percentages / durations / times
            if !hasSymbol {
                if charBefore == "-" || charBefore == "/" || charBefore == ":" { continue }
                if after.hasPrefix("-") || after.hasPrefix("/") || after.hasPrefix(":") { continue }
                if after.range(of: #"^\s?(%|(st|nd|rd|th|am|pm|days?|weeks?|months?|years?|hours?|mins?)\b)"#, options: .regularExpression) != nil { continue }
                if after.range(of: #"^\s?(\#(months.joined(separator: "|")))"#, options: .regularExpression) != nil { continue }
                if before.range(of: #"(\#(months.joined(separator: "|")))\s*$"#, options: .regularExpression) != nil { continue }
            }
            var digits = ns.substring(with: numRange).replacingOccurrences(of: ",", with: "")
            if digits.hasSuffix(".") { digits.removeLast() }
            guard var value = Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX")) else { continue }
            if m.range(at: 3).location != NSNotFound { value *= 1000 }
            guard value > 0, value <= Money.maximum, Money.rounded(value) == value else { continue }
            if hasSymbol { return value }
            if plain == nil { plain = value }
        }
        return plain
    }

    // MARK: Matching helpers

    private static func wordRegex(_ word: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])", options: .caseInsensitive)
    }
    private static func containsWord(_ lower: String, _ words: [String]) -> Bool { containsPhrase(lower, words) }
    private static func containsPhrase(_ lower: String, _ phrases: [String]) -> Bool {
        phrases.contains { p in wordRegex(p).map { $0.firstMatch(in: lower, range: NSRange(location: 0, length: (lower as NSString).length)) != nil } ?? false }
    }
    private static func firstRange(of word: String, in lower: String) -> NSRange? {
        wordRegex(word)?.firstMatch(in: lower, range: NSRange(location: 0, length: (lower as NSString).length))?.range
    }

    private struct FoundAccount { let ref: NamedRef; let range: NSRange }

    private static func findAccounts(_ lower: String, _ accounts: [NamedRef]) -> [FoundAccount] {
        var taken: [NSRange] = []
        var out: [FoundAccount] = []
        for a in accounts.sorted(by: { $0.name.count > $1.name.count }) {
            guard let r = firstRange(of: a.name.lowercased(), in: lower),
                  !taken.contains(where: { NSIntersectionRange($0, r).length > 0 }) else { continue }
            taken.append(r); out.append(FoundAccount(ref: a, range: r))
        }
        return out.sorted { $0.range.location < $1.range.location }
    }

    private static func precededBy(_ range: NSRange, in lower: String, words: [String]) -> Bool {
        let prefix = (lower as NSString).substring(to: range.location).trimmingCharacters(in: .whitespaces)
        return words.contains { prefix.hasSuffix($0) && (prefix.count == $0.count || !(prefix.dropLast($0.count).last?.isLetter ?? false)) }
    }

    /// Best category (and subcategory) for free text such as a merchant name.
    static func suggestCategory(for text: String, kind: TransactionKind, categories: [CategoryRef]) -> (category: UUID?, subcategory: UUID?) {
        let pool = categories.filter { $0.kind.transactionKind == kind }
        let r = matchCategory(text.lowercased(), pool: pool, income: kind == .income)
        return (r.0, r.1)
    }

    private static func matchCategory(_ lower: String, pool: [CategoryRef], income: Bool) -> (UUID?, UUID?) {
        // 1. subcategory names, 2. category names
        for c in pool { for s in c.subcategories where firstRange(of: s.name.lowercased(), in: lower) != nil { return (c.id, s.id) } }
        for c in pool.sorted(by: { $0.name.count > $1.name.count }) where firstRange(of: c.name.lowercased(), in: lower) != nil { return (c.id, nil) }
        // 3. keyword synonyms (longest phrase first), resolved to a category by name
        let table = income ? incomeSynonyms : expenseSynonyms
        let flat = table.flatMap { entry in entry.1.map { (word: $0, category: entry.0) } }.sorted { $0.word.count > $1.word.count }
        for e in flat where firstRange(of: e.word, in: lower) != nil {
            if let c = pool.first(where: { $0.name.caseInsensitiveCompare(e.category) == .orderedSame }) { return (c.id, nil) }
        }
        return (nil, nil)
    }

    // MARK: Date

    private static func extractDate(_ lower: String, context: ParseContext) -> Date {
        let cal = context.calendar, now = context.now
        let today = cal.startOfDay(for: now)
        func noon(_ d: Date) -> Date { cal.date(bySettingHour: 12, minute: 0, second: 0, of: d) ?? d }
        func daysAgo(_ n: Int) -> Date { noon(cal.date(byAdding: .day, value: -n, to: today) ?? today) }

        if lower.contains("day before yesterday") { return daysAgo(2) }
        if containsPhrase(lower, ["yesterday"]) { return daysAgo(1) }
        if let m = lower.range(of: #"(\d+)\s*days?\s+ago"#, options: .regularExpression),
           let n = Int(lower[m].filter(\.isNumber)), n < 3650 { return daysAgo(n) }
        if let m = lower.range(of: #"(\d+)\s*weeks?\s+ago"#, options: .regularExpression),
           let n = Int(lower[m].filter(\.isNumber)), n < 520 { return daysAgo(7 * n) }
        if lower.contains("last week") { return daysAgo(7) }

        if let m = lower.range(of: #"(\d{4})-(\d{2})-(\d{2})"#, options: .regularExpression) {
            let parts = lower[m].split(separator: "-").compactMap { Int($0) }
            if parts.count == 3, let d = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
               cal.component(.month, from: d) == parts[1] { return noon(d) }
        }
        // "march 5" / "5 march" / "5th of march"
        let monthAlt = months.joined(separator: "|")
        let patterns = [#"(\#(monthAlt))\s+(\d{1,2})(?:st|nd|rd|th)?\b"#, #"\b(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?(\#(monthAlt))"#]
        for (idx, p) in patterns.enumerated() {
            guard let r = try? NSRegularExpression(pattern: p), let m = r.firstMatch(in: lower, range: NSRange(location: 0, length: (lower as NSString).length)) else { continue }
            let ns = lower as NSString
            let a = ns.substring(with: m.range(at: 1)), b = ns.substring(with: m.range(at: 2))
            let monthName = idx == 0 ? a : b, dayText = idx == 0 ? b : a
            if let mi = months.firstIndex(of: monthName), let day = Int(dayText) {
                let year = cal.component(.year, from: now)
                if var d = cal.date(from: DateComponents(year: year, month: mi + 1, day: day)), cal.component(.day, from: d) == day {
                    if d > now.addingTimeInterval(86_400), let prev = cal.date(from: DateComponents(year: year - 1, month: mi + 1, day: day)) { d = prev }
                    return noon(d)
                }
            }
        }
        // weekdays: "last friday", "on monday"
        for (i, name) in weekdays.enumerated() where firstRange(of: name, in: lower) != nil {
            let target = i + 1                                   // Calendar weekday: Sunday = 1
            let todayWeekday = cal.component(.weekday, from: today)
            var diff = (todayWeekday - target + 7) % 7
            let isLast = lower.contains("last \(name)")
            if diff == 0 && isLast { diff = 7 }
            return daysAgo(diff)
        }
        return now
    }

    // MARK: Payee

    private static func extractPayee(_ text: String, accounts: [NamedRef]) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(?:\bat|\bfrom|\bto|@)\s+([A-Z0-9][\p{L}\p{N}&'’.\-]*(?:\s+[A-Z0-9][\p{L}\p{N}&'’.\-]*)*)"#) else { return "" }
        let ns = text as NSString
        let banned = Set(months + weekdays + ["today", "yesterday", "tonight"])
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var candidate = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!- "))
            // drop trailing date words ("Starbucks Yesterday")
            var words = candidate.split(separator: " ").map(String.init)
            while let last = words.last, banned.contains(last.lowercased()) { words.removeLast() }
            candidate = words.joined(separator: " ")
            guard !candidate.isEmpty, !banned.contains(candidate.lowercased()) else { continue }
            if accounts.contains(where: { $0.name.caseInsensitiveCompare(candidate) == .orderedSame }) { continue }
            if candidate.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }) { continue }
            return candidate
        }
        return ""
    }
}

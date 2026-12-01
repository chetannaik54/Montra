import Foundation

struct ParsedBankSMS: Equatable {
    var kind: TransactionKind          // .expense (debit) or .income (credit)
    var amount: Decimal
    var date: Date?                    // nil when the message has no date
    var accountLast4: String?          // last digits of the account/card, if present
    var merchant: String
    var balanceAfter: Decimal?
    var reference: String?
    var confidence: Int                // 0...100
}

/// Parses typical Indian bank / UPI / card alert SMS (HDFC, SBI, ICICI, Axis, Kotak, UPI apps …).
/// Fully on-device and deterministic. Returns nil for anything that is not a completed
/// debit/credit alert (OTPs, promotions, failed or pending transactions, due reminders).
enum BankSMSParser {
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let debitWords = ["debited", "spent", "withdrawn", "purchase", "paid", "sent"]
    private static let creditWords = ["credited", "received", "deposited", "refunded", "refund", "reversed"]

    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedBankSMS? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.count >= 10, raw.count <= 1000 else { return nil }
        let lower = raw.lowercased()
        let strong = matches(lower, #"\b(debited|credited)\b"#)

        if !strong, matches(lower, #"\b(otp|one[- ]time password|verification code|passcode)\b[^.]{0,50}\b\d{4,8}\b|\b\d{4,8}\b[^.]{0,20}\b(is|as)\b[^.]{0,12}\b(otp|code)\b"#) { return nil }
        if matches(lower, #"\b(failed|declined|unsuccessful|insufficient|not processed|cancelled|canceled)\b"#) { return nil }
        if !strong, matches(lower, #"will be (debited|credited)|\bis due\b|\bdue (on|by)\b|minimum (amount )?due|payment request|collect request|requested money"#) { return nil }
        if !strong, !matches(lower, #"\bspent\b"#),
           matches(lower, #"pre[- ]?approved|apply now|limited time|congratulations|loan offer|\boffer\b|click (here|on|the link)|win\b"#) { return nil }

        guard let kind = detectKind(lower), let amount = extractAmount(raw) else { return nil }

        let last4 = extractLast4(raw)
        let merchant = extractMerchant(raw, kind: kind)
        let date = extractDate(lower, now: now, calendar: calendar)
        var confidence = 40
        if last4 != nil { confidence += 20 }
        if !merchant.isEmpty { confidence += 20 }
        if date != nil { confidence += 20 }
        return ParsedBankSMS(kind: kind, amount: amount, date: date, accountLast4: last4, merchant: merchant,
                             balanceAfter: extractBalance(raw), reference: extractReference(raw), confidence: confidence)
    }

    // MARK: Helpers

    private static func regex(_ p: String) -> NSRegularExpression? { try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    private static func matches(_ s: String, _ p: String) -> Bool {
        regex(p)?.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }
    private static func firstGroup(_ p: String, in s: String, group: Int = 1) -> String? {
        let ns = s as NSString
        guard let m = regex(p)?.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > group, m.range(at: group).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: group))
    }
    private static func decimal(_ s: String) -> Decimal? {
        var t = s.replacingOccurrences(of: ",", with: "")
        if t.hasSuffix(".") { t.removeLast() }
        guard let v = Decimal(string: t, locale: Locale(identifier: "en_US_POSIX")), v >= 0, v <= Money.maximum,
              Money.rounded(v) == v else { return nil }
        return v
    }

    // MARK: Kind & amount

    private static func detectKind(_ lower: String) -> TransactionKind? {
        func earliest(_ words: [String]) -> Int? {
            words.compactMap { w in lower.range(of: "\\b\(w)\\b", options: .regularExpression).map { lower.distance(from: lower.startIndex, to: $0.lowerBound) } }.min()
        }
        switch (earliest(debitWords), earliest(creditWords)) {
        case (nil, nil): return nil
        case (let d?, nil): _ = d; return .expense
        case (nil, _?): return .income
        case (let d?, let c?): return d < c ? .expense : .income
        }
    }

    private static func extractAmount(_ raw: String) -> Decimal? {
        let ns = raw as NSString
        if let r = regex(#"(?:rs\.?|inr|₹)\s*([\d,]+(?:\.\d{1,2})?)"#) {
            for m in r.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
                let start = max(0, m.range.location - 40)
                let before = ns.substring(with: NSRange(location: start, length: m.range.location - start)).lowercased()
                // skip balances / limits / dues: keyword directly before the amount (no digits or full stop in between)
                if before.range(of: #"(?:avl|available|bal(?:ance)?|limit|lmt|outstanding|total due|min(?:imum)? due)[^.\d]{0,12}$"#, options: .regularExpression) != nil { continue }
                if let v = decimal(ns.substring(with: m.range(at: 1))), v > 0 { return v }
            }
        }
        // "debited by 500.00" without a currency marker
        if let g = firstGroup(#"(?:debited|credited|spent|withdrawn|received)\s*(?:by|for|with|of)?\s*([\d,]+\.\d{2})\b"#, in: raw), let v = decimal(g), v > 0 { return v }
        return nil
    }

    // MARK: Account, merchant, balance, reference

    private static func extractLast4(_ raw: String) -> String? {
        guard let digits = firstGroup(#"(?:a/c|\bacct?\b|\baccount\b|\bcard\b)(?:(?!rs\.?|inr|₹)[^\d]){0,30}?(\d{3,})"#, in: raw) else { return nil }
        return String(digits.suffix(4))
    }

    private static let badMerchantStart = #"^(?:your|a/c|ac|acct|account|card|vpa|the|my|upi|rs|inr|xx+|bank)(?![a-z])"#

    private static func extractMerchant(_ raw: String, kind: TransactionKind) -> String {
        if let handle = firstGroup(#"\bVPA\s+([\w.\-]+)@\w+"#, in: raw) { return clean(handle) }
        let leads = kind == .income ? ["from", "by"] : ["at|to|towards", "info[:\\-]?"]
        let ns = raw as NSString
        for lead in leads {
            let p = "\\b(?:\(lead))\\s+([A-Za-z0-9][A-Za-z0-9 &'._\\-/]{1,40}?)(?=\\s+(?:on|via|ref|upi|avl|bal|using|from|dt|dated|date|is|if|call|not|thru|through)\\b|[.,;(]|\\s*$)"
            guard let r = regex(p) else { continue }
            for m in r.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
                let cand = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if cand.range(of: badMerchantStart, options: [.regularExpression, .caseInsensitive]) != nil { continue }
                let cleaned = clean(cand)
                if !cleaned.isEmpty { return cleaned }
            }
        }
        return ""
    }

    private static func clean(_ s: String) -> String {
        var parts = s.split(separator: "/").map(String.init)
        parts = parts.filter { $0.contains { $0.isLetter } }
        var c = (parts.last ?? s).trimmingCharacters(in: CharacterSet(charactersIn: " .-_,;:"))
        c = c.split(separator: " ").joined(separator: " ")
        if c.count > 40 { c = String(c.prefix(40)) }
        if c == c.uppercased(), c.contains(where: \.isLetter) { c = c.capitalized }
        return c
    }

    private static func extractBalance(_ raw: String) -> Decimal? {
        firstGroup(#"\b(?:avl\.?\s*bal(?:ance)?|available\s*bal(?:ance)?|bal(?:ance)?)\s*(?:is)?\s*[:\-]?\s*(?:rs\.?|inr|₹)?\s*([\d,]+(?:\.\d{1,2})?)"#, in: raw).flatMap(decimal)
    }

    private static func extractReference(_ raw: String) -> String? {
        firstGroup(#"(?:\bref(?:erence)?\.?\s*(?:no\.?|number|id)?|\butr\b|\brrn\b|\btxn\s*(?:id|no)?)\s*[:\-]?\s*([A-Za-z0-9]{6,})"#, in: raw)
    }

    // MARK: Date

    private static func extractDate(_ lower: String, now: Date, calendar: Calendar) -> Date? {
        func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
            guard (1...12).contains(m), (1...31).contains(d),
                  let date = calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12)),
                  calendar.component(.day, from: date) == d, calendar.component(.month, from: date) == m else { return nil }
            return calendar.isDate(date, inSameDayAs: now) ? now : date
        }
        func year(_ s: String?) -> Int? {
            guard let s, let n = Int(s) else { return nil }
            return s.count <= 2 ? 2000 + n : n
        }
        func yearOrCurrent(_ y: Int?, month: Int, day: Int) -> Int {
            if let y { return y }
            let cur = calendar.component(.year, from: now)
            if let d = calendar.date(from: DateComponents(year: cur, month: month, day: day, hour: 12)), d > now.addingTimeInterval(86_400) { return cur - 1 }
            return cur
        }
        let ns = lower as NSString
        // yyyy-mm-dd
        if let r = try? NSRegularExpression(pattern: #"\b(\d{4})-(\d{1,2})-(\d{1,2})\b"#), let m = r.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)),
           let y = Int(ns.substring(with: m.range(at: 1))), let mo = Int(ns.substring(with: m.range(at: 2))), let d = Int(ns.substring(with: m.range(at: 3))) { return make(y, mo, d) }
        // dd-mm-yy / dd/mm/yyyy
        if let r = try? NSRegularExpression(pattern: #"\b(\d{1,2})[-/](\d{1,2})[-/](\d{2,4})\b"#), let m = r.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)),
           let d = Int(ns.substring(with: m.range(at: 1))), let mo = Int(ns.substring(with: m.range(at: 2))), let y = year(ns.substring(with: m.range(at: 3))) { return make(y, mo, d) }
        // 01Dec25 / 01-Dec-2025 / 1 Dec 2025 / 01-Dec
        let monthAlt = months.joined(separator: "|")
        if let r = try? NSRegularExpression(pattern: "\\b(\\d{1,2})[-\\s]?(\(monthAlt))[a-z]*[-\\s,]*(\\d{2,4})?\\b"),
           let m = r.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)),
           let d = Int(ns.substring(with: m.range(at: 1))), let mi = months.firstIndex(of: ns.substring(with: m.range(at: 2))) {
            let y = m.range(at: 3).location != NSNotFound ? year(ns.substring(with: m.range(at: 3))) : nil
            return make(yearOrCurrent(y, month: mi + 1, day: d), mi + 1, d)
        }
        return nil
    }
}

import Foundation

/// Decimal helpers. All monetary values in Montra are `Decimal`; `Double` is used
/// only at the presentation edge (Swift Charts).
enum Money {
    static let maximum = Decimal(string: "999999999999.99")!

    /// Rounds half away from zero (matches what users expect on a statement).
    static func rounded(_ value: Decimal, scale: Int = 2) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, scale, .plain)
        return output
    }

    /// Strictly parses user text. Rejects trailing garbage, negatives, zero,
    /// more than 2 fraction digits, and values above `maximum`.
    static func parsePositive(_ text: String, locale: Locale = .current) -> Decimal? {
        guard let value = parse(text, locale: locale), value > 0 else { return nil }
        return value
    }

    /// Parses any (possibly negative / zero) amount with at most 2 fraction digits.
    static func parse(_ text: String, locale: Locale = .current, scale: Int = 2) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.generatesDecimalNumbers = true
        guard let number = formatter.number(from: trimmed) as? NSDecimalNumber else { return nil }
        let value = number.decimalValue
        guard value.isFinite, abs(value) <= maximum else { return nil }
        guard rounded(value, scale: scale) == value else { return nil }
        return value
    }

    /// Form-field parsing: locale-aware first, then canonical ("1234.5"), max `scale` decimals.
    static func parseField(_ text: String, positive: Bool = false, scale: Int = 2) -> Decimal? {
        let v = parse(text, scale: scale)
            ?? fromCanonical(text.trimmingCharacters(in: .whitespaces)).flatMap { rounded($0, scale: scale) == $0 ? $0 : nil }
        guard let v else { return nil }
        if positive && v <= 0 { return nil }
        return v
    }

    static func format(_ value: Decimal, currencyCode: String) -> String {
        value.formatted(.currency(code: currencyCode))
    }

    static func percent(_ fraction: Decimal) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// Locale-aware, ungrouped text suitable for pre-filling an editable amount field.
    static func editableString(_ value: Decimal, locale: Locale = .current) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f.string(from: NSDecimalNumber(decimal: value)) ?? canonicalString(value)
    }

    /// Locale-independent string used for backups (lossless).
    static func canonicalString(_ value: Decimal) -> String {
        "\(value)"   // Decimal.description is always POSIX ("1234.5")
    }

    static func fromCanonical(_ text: String) -> Decimal? {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Presentation-only conversion for charts.
    static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}

import Foundation

enum CurrencyOptions {
    static let common = ["USD", "EUR", "GBP", "INR", "AUD", "CAD", "JPY", "CHF", "SGD", "AED"]

    /// Common currencies, with `code` (e.g. the device's own currency) prepended if missing.
    static func list(including code: String) -> [String] {
        common.contains(code) ? common : [code] + common
    }
}

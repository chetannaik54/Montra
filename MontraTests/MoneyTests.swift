import XCTest
@testable import Montra

final class MoneyTests: XCTestCase {
    let us = Locale(identifier: "en_US")
    let de = Locale(identifier: "de_DE")

    func testParsesValidAmounts() {
        XCTAssertEqual(Money.parsePositive("12.34", locale: us), Decimal(string: "12.34"))
        XCTAssertEqual(Money.parsePositive("1,234.50", locale: us), Decimal(string: "1234.5"))
        XCTAssertEqual(Money.parsePositive("100", locale: us), 100)
        XCTAssertEqual(Money.parsePositive("12,34", locale: de), Decimal(string: "12.34"))
    }

    func testRejectsInvalidAmounts() {
        for bad in ["", "  ", "abc", "12abc", "0", "-5", "1.234", "1e5x", "99999999999999"] {
            XCTAssertNil(Money.parsePositive(bad, locale: us), "should reject \(bad)")
        }
    }

    func testParseAllowsNegativeAndZero() {
        XCTAssertEqual(Money.parse("-50.25", locale: us), Decimal(string: "-50.25"))
        XCTAssertEqual(Money.parse("0", locale: us), 0)
    }

    func testDecimalIsExact() {
        let a = Decimal(string: "0.1")!, b = Decimal(string: "0.2")!
        XCTAssertEqual(a + b, Decimal(string: "0.3")!)
    }

    func testRoundingHalfAwayFromZero() {
        XCTAssertEqual(Money.rounded(Decimal(string: "2.345")!), Decimal(string: "2.35")!)
        XCTAssertEqual(Money.rounded(Decimal(string: "-2.345")!), Decimal(string: "-2.35")!)
        XCTAssertEqual(Money.rounded(Decimal(string: "2.344")!), Decimal(string: "2.34")!)
    }

    func testCanonicalRoundTripIsLossless() {
        for s in ["0.01", "123456789012.99", "-45.5", "1000000"] {
            let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))!
            XCTAssertEqual(Money.fromCanonical(Money.canonicalString(d)), d)
        }
    }

    func testEditableStringRoundTrips() {
        let d = Decimal(string: "1234.5")!
        XCTAssertEqual(Money.parse(Money.editableString(d, locale: de), locale: de), d)
        XCTAssertEqual(Money.parse(Money.editableString(d, locale: us), locale: us), d)
    }
}

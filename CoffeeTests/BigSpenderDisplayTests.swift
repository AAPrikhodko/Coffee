import XCTest
@testable import Coffee

final class BigSpenderDisplayTests: XCTestCase {

    private let snapshot = FXSnapshot(
        date: Date(timeIntervalSince1970: 0),
        base: "EUR",
        fetchedAt: Date(timeIntervalSince1970: 0),
        source: "test",
        rates: ["USD": Decimal(string: "1.10")!, "RUB": 100]
    )

    func test_anchorCurrency_isShownAsIs() {
        let display = BigSpenderDisplay(baseCurrencyCode: "eur", fxSnapshot: snapshot)
        XCTAssertEqual(display.amount(anchorAmount: 1000), Money(amount: 1000, currencyCode: "EUR"))
    }

    func test_smallAmounts_roundToWholeUnits() {
        let display = BigSpenderDisplay(baseCurrencyCode: "USD", fxSnapshot: snapshot)
        // 45 × 1.10 = 49.5
        XCTAssertEqual(display.amount(anchorAmount: 45), Money(amount: 50, currencyCode: "USD"))
    }

    func test_largeAmounts_roundToTwoSignificantDigits() {
        let display = BigSpenderDisplay(baseCurrencyCode: "RUB", fxSnapshot: snapshot)
        // 1234 × 100 = 123 400
        XCTAssertEqual(display.amount(anchorAmount: 1234), Money(amount: 120_000, currencyCode: "RUB"))
    }

    func test_missingRate_fallsBackToAnchor() {
        let display = BigSpenderDisplay(baseCurrencyCode: "GEL", fxSnapshot: snapshot)
        XCTAssertEqual(display.amount(anchorAmount: 1000), Money(amount: 1000, currencyCode: "EUR"))
    }

    func test_noSnapshot_fallsBackToAnchor() {
        let display = BigSpenderDisplay(baseCurrencyCode: "USD", fxSnapshot: nil)
        XCTAssertEqual(display.amount(anchorAmount: 1000), Money(amount: 1000, currencyCode: "EUR"))
    }
}

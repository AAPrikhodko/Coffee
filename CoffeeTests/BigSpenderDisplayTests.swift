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
        let display = BigSpenderDisplay(baseCurrencyCode: "usd", fxSnapshot: snapshot)
        XCTAssertEqual(display.amount(anchorAmount: 60), Money(amount: 60, currencyCode: "USD"))
    }

    func test_smallAmounts_roundToWholeUnits() {
        let display = BigSpenderDisplay(baseCurrencyCode: "EUR", fxSnapshot: snapshot)
        // 60 / 1.10 = 54.54…
        XCTAssertEqual(display.amount(anchorAmount: 60), Money(amount: 55, currencyCode: "EUR"))
    }

    func test_largeAmounts_roundToTwoSignificantDigits() {
        let display = BigSpenderDisplay(baseCurrencyCode: "RUB", fxSnapshot: snapshot)
        // 60 / 1.10 × 100 = 5 454.5…
        XCTAssertEqual(display.amount(anchorAmount: 60), Money(amount: 5500, currencyCode: "RUB"))
    }

    func test_missingRate_fallsBackToAnchor() {
        let display = BigSpenderDisplay(baseCurrencyCode: "GEL", fxSnapshot: snapshot)
        XCTAssertEqual(display.amount(anchorAmount: 60), Money(amount: 60, currencyCode: "USD"))
    }

    func test_noSnapshot_fallsBackToAnchor() {
        let display = BigSpenderDisplay(baseCurrencyCode: "EUR", fxSnapshot: nil)
        XCTAssertEqual(display.amount(anchorAmount: 60), Money(amount: 60, currencyCode: "USD"))
    }
}

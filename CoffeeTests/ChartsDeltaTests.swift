import XCTest
@testable import Coffee

final class ChartsDeltaTests: XCTestCase {

    // MARK: - Nil cases (no comparison useful)

    func test_nilPrevious_returnsNil() {
        XCTAssertNil(ChartsDelta.compute(current: 10, previous: nil))
    }

    func test_zeroPrevious_returnsNil() {
        XCTAssertNil(ChartsDelta.compute(current: 10, previous: 0))
    }

    func test_negativePrevious_returnsNil() {
        // Defensive — Decimal totals shouldn't go negative in our
        // domain, but the contract is "no baseline → nil".
        XCTAssertNil(ChartsDelta.compute(current: 10, previous: -5))
    }

    func test_unchangedValues_returnNil() {
        XCTAssertNil(ChartsDelta.compute(current: 100, previous: 100))
    }

    func test_belowThreshold_returnsNil() {
        // 0.4% would round to 0% on display.
        XCTAssertNil(ChartsDelta.compute(current: Decimal(string: "100.4")!, previous: 100))
        XCTAssertNil(ChartsDelta.compute(current: Decimal(string: "99.6")!,  previous: 100))
    }

    // MARK: - Up / down direction

    func test_increase_returnsUp() {
        let delta = ChartsDelta.compute(current: 110, previous: 100)
        XCTAssertEqual(delta?.direction, .up)
        XCTAssertEqual(delta?.percent ?? 0, 10, accuracy: 0.001)
    }

    func test_decrease_returnsDown() {
        let delta = ChartsDelta.compute(current: 90, previous: 100)
        XCTAssertEqual(delta?.direction, .down)
        XCTAssertEqual(delta?.percent ?? 0, 10, accuracy: 0.001)
    }

    func test_atThreshold_returnsValue() {
        // 0.5% is exactly at the threshold; should pass.
        let delta = ChartsDelta.compute(current: Decimal(string: "100.5")!, previous: 100)
        XCTAssertEqual(delta?.direction, .up)
        XCTAssertEqual(delta?.percent ?? 0, 0.5, accuracy: 0.0001)
    }

    func test_largeIncrease_returnsCorrectMagnitude() {
        // current=300 vs previous=100 → +200%
        let delta = ChartsDelta.compute(current: 300, previous: 100)
        XCTAssertEqual(delta?.direction, .up)
        XCTAssertEqual(delta?.percent ?? 0, 200, accuracy: 0.001)
    }

    func test_currentZeroVsPositivePrevious_returnsDownHundred() {
        // current=0, previous=100 → -100% → magnitude 100, direction down
        let delta = ChartsDelta.compute(current: 0, previous: 100)
        XCTAssertEqual(delta?.direction, .down)
        XCTAssertEqual(delta?.percent ?? 0, 100, accuracy: 0.001)
    }

    func test_decimalPrecision_preservesFractionalPercent() {
        // current=12.345, previous=10 → +23.45%
        let delta = ChartsDelta.compute(
            current: Decimal(string: "12.345")!,
            previous: 10
        )
        XCTAssertEqual(delta?.direction, .up)
        XCTAssertEqual(delta?.percent ?? 0, 23.45, accuracy: 0.001)
    }
}

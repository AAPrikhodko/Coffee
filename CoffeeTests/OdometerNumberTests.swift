import XCTest
@testable import Coffee

/// Unit tests for `OdometerNumber.positionedDigits(of:)` (C64
/// polish v2). The View itself isn't tested — its behaviour is
/// 100% SwiftUI animation, exercised manually in the smoke. The
/// pure-core digit decomposition is the testable surface and the
/// piece that, if broken, silently mis-positions every cell in
/// every host of the component.
final class OdometerNumberTests: XCTestCase {

    typealias PD = OdometerNumber.PositionedDigit

    // MARK: - Single digit

    func test_zero_returnsSingleZeroAtUnits() {
        // 0 must render as a single "0" cell — not an empty HStack
        // — otherwise the host has nothing to show in the empty-
        // state count display.
        XCTAssertEqual(
            OdometerNumber.positionedDigits(of: 0),
            [PD(position: 0, digit: 0)]
        )
    }

    func test_singleDigit_returnsSingleEntry() {
        XCTAssertEqual(
            OdometerNumber.positionedDigits(of: 7),
            [PD(position: 0, digit: 7)]
        )
    }

    // MARK: - Multi-digit, highest place first

    func test_twoDigits_returnsHighPlaceFirst() {
        // "12" → tens=1 (position 1), units=2 (position 0).
        // Iteration order is left-to-right, matching the printed
        // number — `ForEach` will render them in that order.
        XCTAssertEqual(
            OdometerNumber.positionedDigits(of: 12),
            [
                PD(position: 1, digit: 1),
                PD(position: 0, digit: 2)
            ]
        )
    }

    func test_threeDigits_returnsHighPlaceFirst() {
        XCTAssertEqual(
            OdometerNumber.positionedDigits(of: 195),
            [
                PD(position: 2, digit: 1),
                PD(position: 1, digit: 9),
                PD(position: 0, digit: 5)
            ]
        )
    }

    // MARK: - Position stability across digit-count growth

    func test_growthFrom99To100_sharedPositionsKeepIDs() {
        // The whole point of position-from-right ids: when value
        // grows from 99 to 100, the units & tens cells keep their
        // positions (0 and 1) and only the new hundreds cell
        // (position 2) is inserted. SwiftUI's `ForEach(id: \.position)`
        // animates the digit change inside the kept cells and
        // transitions the new cell in from the leading edge.
        let before = OdometerNumber.positionedDigits(of: 99)
        let after = OdometerNumber.positionedDigits(of: 100)

        let beforePositions = Set(before.map(\.position))
        let afterPositions = Set(after.map(\.position))

        XCTAssertTrue(beforePositions.isSubset(of: afterPositions),
                      "Tens & units ids must persist across the digit-count change")
        XCTAssertTrue(afterPositions.contains(2),
                      "Hundreds position must appear")

        // And the digit values themselves: tens 9 → 0, units 9 → 0.
        XCTAssertEqual(after.first(where: { $0.position == 2 })?.digit, 1)
        XCTAssertEqual(after.first(where: { $0.position == 1 })?.digit, 0)
        XCTAssertEqual(after.first(where: { $0.position == 0 })?.digit, 0)
    }

    func test_shrinkFrom100To9_leadingPositionsDisappear() {
        let before = OdometerNumber.positionedDigits(of: 100)
        let after = OdometerNumber.positionedDigits(of: 9)

        XCTAssertEqual(after.count, 1)
        XCTAssertEqual(after.first?.position, 0)
        XCTAssertEqual(after.first?.digit, 9)
        // Hundreds & tens cells in `before` no longer exist —
        // SwiftUI applies the .removal transition on each.
        XCTAssertTrue(before.contains(where: { $0.position == 2 }))
        XCTAssertTrue(before.contains(where: { $0.position == 1 }))
    }

    // MARK: - Negative values + magnitude trap defence

    func test_negative_returnsAbsoluteDigits() {
        // Sign rendering happens in the View; the function returns
        // the digits of `abs(value)`.
        XCTAssertEqual(
            OdometerNumber.positionedDigits(of: -42),
            [
                PD(position: 1, digit: 4),
                PD(position: 0, digit: 2)
            ]
        )
    }

    func test_intMin_doesNotTrap() {
        // `abs(Int.min)` traps; the implementation routes through
        // `magnitude` + `Int(clamping:)` to stay total. Verifies
        // we don't crash; the exact digit list isn't pinned because
        // `Int.min.magnitude` is platform-dependent (10^18 / 10^9).
        let result = OdometerNumber.positionedDigits(of: .min)
        XCTAssertFalse(result.isEmpty)
        // Highest-place position is the array's first element by
        // contract (high → low).
        XCTAssertEqual(result.first?.position, result.count - 1)
    }
}

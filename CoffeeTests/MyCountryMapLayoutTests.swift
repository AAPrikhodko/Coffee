import XCTest
import MapKit
@testable import Coffee

final class MyCountryMapLayoutTests: XCTestCase {

    private func coords(_ lat: Double, _ lon: Double) -> Location.Coordinates {
        Location.Coordinates(latitude: lat, longitude: lon)
    }

    private func city(_ name: String, cups: Int) -> GeoMapCity {
        GeoMapCity(
            id: "GE:\(name)",
            name: name,
            countryCode: "GE",
            coordinates: coords(41.7, 44.8),
            cupsCount: cups,
            recordIDs: [],
            firstVisit: .distantPast,
            lastVisit: .distantPast
        )
    }

    private func contains(_ rect: MKMapRect, _ c: Location.Coordinates) -> Bool {
        rect.contains(MKMapPoint(c.clCoordinate))
    }

    // MARK: - Bubble diameter

    func test_bubbleDiameter_oneCupIsMinimum() {
        XCTAssertEqual(MyCountryMapLayout.bubbleDiameter(cups: 1), MyCountryMapLayout.minBubbleDiameter)
    }

    func test_bubbleDiameter_zeroOrNegativeTreatedAsOne() {
        XCTAssertEqual(MyCountryMapLayout.bubbleDiameter(cups: 0), MyCountryMapLayout.minBubbleDiameter)
        XCTAssertEqual(MyCountryMapLayout.bubbleDiameter(cups: -3), MyCountryMapLayout.minBubbleDiameter)
    }

    func test_bubbleDiameter_growsSubLinearly() {
        let one = MyCountryMapLayout.bubbleDiameter(cups: 1)
        let five = MyCountryMapLayout.bubbleDiameter(cups: 5)
        let ten = MyCountryMapLayout.bubbleDiameter(cups: 10)
        XCTAssertLessThan(one, five)
        XCTAssertLessThan(five, ten)
        XCTAssertLessThan(ten - five, five - one)
    }

    func test_bubbleDiameter_capsAtMaximum() {
        XCTAssertEqual(MyCountryMapLayout.bubbleDiameter(cups: 10_000), MyCountryMapLayout.maxBubbleDiameter)
    }

    // MARK: - Leading city

    func test_leadingCity_mostCupsWins() {
        let lead = MyCountryMapLayout.leadingCity([city("Batumi", cups: 3), city("Tbilisi", cups: 9)])
        XCTAssertEqual(lead?.name, "Tbilisi")
    }

    func test_leadingCity_tieIsAlphabetical() {
        let lead = MyCountryMapLayout.leadingCity([city("Kutaisi", cups: 4), city("Batumi", cups: 4)])
        XCTAssertEqual(lead?.name, "Batumi")
    }

    func test_leadingCity_emptyIsNil() {
        XCTAssertNil(MyCountryMapLayout.leadingCity([]))
    }

    // MARK: - Focus rect

    func test_focusRect_coversMainlandAndCities() {
        let mainland = [coords(41, 40), coords(43, 40), coords(43, 46), coords(41, 46)]
        let outlier = coords(40.5, 46.5)
        let rect = MyCountryMapLayout.focusRect(countryRings: [mainland], cities: [outlier], fallbackCenter: nil)
        XCTAssertNotNil(rect)
        XCTAssertTrue(contains(rect!, coords(42, 43)))
        XCTAssertTrue(contains(rect!, outlier))
    }

    func test_focusRect_ignoresSmallOverseasRings() {
        let mainland = (0..<20).map { i in coords(43 + Double(i % 5) * 1.5, -4 + Double(i / 5) * 3) }
        let reunion = [coords(-21, 55), coords(-21.3, 55.8), coords(-20.9, 55.5)]
        let rect = MyCountryMapLayout.focusRect(countryRings: [reunion, mainland], cities: [], fallbackCenter: nil)
        XCTAssertNotNil(rect)
        XCTAssertFalse(contains(rect!, coords(-21, 55)))
        XCTAssertTrue(contains(rect!, coords(46, 2)))
    }

    func test_focusRect_singleCityGetsMinimumSpan() {
        let rect = MyCountryMapLayout.focusRect(countryRings: [], cities: [coords(1.29, 103.85)], fallbackCenter: nil)
        XCTAssertNotNil(rect)
        let meters = rect!.width / MKMapPointsPerMeterAtLatitude(1.29)
        XCTAssertGreaterThanOrEqual(meters, MyCountryMapLayout.minFocusSpanMeters - 1)
    }

    func test_focusRect_noRingsNoCitiesUsesFallback() {
        let center = coords(35.9, 14.5)
        let rect = MyCountryMapLayout.focusRect(countryRings: [], cities: [], fallbackCenter: center)
        XCTAssertNotNil(rect)
        XCTAssertTrue(contains(rect!, center))
    }

    func test_focusRect_nothingAtAllIsNil() {
        XCTAssertNil(MyCountryMapLayout.focusRect(countryRings: [], cities: [], fallbackCenter: nil))
    }

    func test_focusRect_absurdUnionFallsBackToCities() {
        let mainland = [coords(50, 30), coords(70, 30), coords(70, 179), coords(50, 179)]
        let farCity = coords(40, -100)
        let rect = MyCountryMapLayout.focusRect(countryRings: [mainland], cities: [farCity], fallbackCenter: nil)
        XCTAssertNotNil(rect)
        XCTAssertLessThan(rect!.width, MKMapSize.world.width / 2)
        XCTAssertTrue(contains(rect!, farCity))
    }

    // MARK: - Boundary

    func test_boundaryRect_containsFocusWithMargin() {
        let focus = MKMapRect(x: 1000, y: 1000, width: 400, height: 200)
        let boundary = MyCountryMapLayout.boundaryRect(around: focus)
        XCTAssertTrue(boundary.contains(focus))
        XCTAssertEqual(boundary.width, 800, accuracy: 0.001)
        XCTAssertEqual(boundary.height, 400, accuracy: 0.001)
    }
}

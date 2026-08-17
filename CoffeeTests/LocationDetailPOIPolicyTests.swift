import XCTest
@testable import Coffee

final class LocationDetailPOIPolicyTests: XCTestCase {

    private static let center = Location.Coordinates(latitude: 51.5125, longitude: -0.1240)

    private func poi(
        name: String,
        lat: Double,
        lon: Double
    ) -> Location.NearbyPOI {
        Location.NearbyPOI(
            name: name,
            category: .cafe,
            coordinates: Location.Coordinates(latitude: lat, longitude: lon),
            address: "\(name) address",
            cityName: "London",
            countryCode: "GB"
        )
    }

    // MARK: - shouldRefetchPOIs

    func test_shouldRefetch_trueOnFirstFetch() {
        XCTAssertTrue(
            LocationDetailPOIPolicy.shouldRefetchPOIs(
                lastCenter: nil,
                lastHalfSpanMeters: nil,
                newCenter: Self.center,
                newHalfSpanMeters: 800
            )
        )
    }

    func test_shouldRefetch_falseOnSmallPan() {
        let last = Self.center
        let nudged = Location.Coordinates(
            latitude: last.latitude,
            longitude: last.longitude + 0.0005
        )
        XCTAssertFalse(
            LocationDetailPOIPolicy.shouldRefetchPOIs(
                lastCenter: last,
                lastHalfSpanMeters: 800,
                newCenter: nudged,
                newHalfSpanMeters: 800
            )
        )
    }

    func test_shouldRefetch_trueOnLargePan() {
        let last = Self.center
        let far = Location.Coordinates(
            latitude: last.latitude + 0.01,
            longitude: last.longitude
        )
        XCTAssertTrue(
            LocationDetailPOIPolicy.shouldRefetchPOIs(
                lastCenter: last,
                lastHalfSpanMeters: 800,
                newCenter: far,
                newHalfSpanMeters: 800
            )
        )
    }

    func test_shouldRefetch_trueOnLargeZoomChange() {
        XCTAssertTrue(
            LocationDetailPOIPolicy.shouldRefetchPOIs(
                lastCenter: Self.center,
                lastHalfSpanMeters: 800,
                newCenter: Self.center,
                newHalfSpanMeters: 400
            )
        )
    }

    // MARK: - mergePOIs

    func test_mergePOIs_unionsByStableKey() {
        let existing = poi(name: "Alpha Cafe", lat: 51.5125, lon: -0.1240)
        let incoming = poi(name: "Alpha Cafe", lat: 51.5125, lon: -0.1240)
        let merged = LocationDetailPOIPolicy.mergePOIs(
            existing: [existing],
            incoming: [incoming],
            viewportCenter: Self.center,
            halfSpanMeters: 800
        )
        XCTAssertEqual(merged.count, 1)
    }

    func test_mergePOIs_dedupesDifferentUUIDsSameVenue() {
        let a = Location.NearbyPOI(
            id: UUID(),
            name: "Snap Cafe",
            category: .cafe,
            coordinates: Self.center,
            address: "Old",
            cityName: nil,
            countryCode: "GB"
        )
        let b = Location.NearbyPOI(
            id: UUID(),
            name: "Snap Cafe",
            category: .cafe,
            coordinates: Self.center,
            address: "New",
            cityName: nil,
            countryCode: "GB"
        )
        let merged = LocationDetailPOIPolicy.mergePOIs(
            existing: [a],
            incoming: [b],
            viewportCenter: Self.center,
            halfSpanMeters: 800
        )
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.address, "New")
    }

    func test_mergePOIs_prunesOutsideRetentionDisc() {
        let near = poi(name: "Near", lat: 51.5125, lon: -0.1240)
        let far = poi(name: "Far", lat: 52.0, lon: -0.1240)
        let merged = LocationDetailPOIPolicy.mergePOIs(
            existing: [near, far],
            incoming: [],
            viewportCenter: Self.center,
            halfSpanMeters: 500
        )
        XCTAssertEqual(merged.map(\.name), ["Near"])
    }
}

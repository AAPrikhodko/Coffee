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

    // MARK: - nearbyRecentPlaces (C100c)

    private func place(
        name: String?,
        lat: Double,
        lon: Double,
        address: String = "Some address"
    ) -> Location.Place {
        Location.Place(
            name: name,
            coordinates: Location.Coordinates(latitude: lat, longitude: lon),
            address: address,
            cityName: "London",
            countryCode: "GB",
            placeTypeID: "cafe"
        )
    }

    func test_nearbyRecentPlaces_keepsOnlyPlacesInsideViewport() {
        let inside = place(name: "Inside", lat: 51.5126, lon: -0.1240)
        let outside = place(name: "Outside", lat: 51.6000, lon: -0.1240)

        let result = LocationDetailPOIPolicy.nearbyRecentPlaces(
            from: [inside, outside],
            viewportCenter: Self.center,
            halfSpanMeters: 800,
            excluding: []
        )

        XCTAssertEqual(result.map(\.name), ["Inside"])
    }

    func test_nearbyRecentPlaces_sortsByDistance() {
        let far = place(name: "Far", lat: 51.5160, lon: -0.1240)
        let near = place(name: "Near", lat: 51.5126, lon: -0.1240)
        let mid = place(name: "Mid", lat: 51.5140, lon: -0.1240)

        let result = LocationDetailPOIPolicy.nearbyRecentPlaces(
            from: [far, near, mid],
            viewportCenter: Self.center,
            halfSpanMeters: 2_000,
            excluding: []
        )

        XCTAssertEqual(result.map(\.name), ["Near", "Mid", "Far"])
    }

    func test_nearbyRecentPlaces_excludesVenuesAlreadyReturnedByMapKit() {
        // Same venue, distinct object identities — the dedupe has to
        // work off name + coords, not `id`.
        let duplicate = place(name: "Snap Cafe", lat: 51.5125, lon: -0.1240)
        let own = place(name: "Hidden Gem", lat: 51.5126, lon: -0.1240)
        let mapKitResult = poi(name: "Snap Cafe", lat: 51.5125, lon: -0.1240)

        let result = LocationDetailPOIPolicy.nearbyRecentPlaces(
            from: [duplicate, own],
            viewportCenter: Self.center,
            halfSpanMeters: 800,
            excluding: [mapKitResult]
        )

        XCTAssertEqual(result.map(\.name), ["Hidden Gem"])
    }

    func test_nearbyRecentPlaces_dedupesRepeatVisitsToTheSameSpot() {
        let first = place(name: "Daily", lat: 51.5125, lon: -0.1240)
        let second = place(name: "Daily", lat: 51.5125, lon: -0.1240)

        let result = LocationDetailPOIPolicy.nearbyRecentPlaces(
            from: [first, second],
            viewportCenter: Self.center,
            halfSpanMeters: 800,
            excluding: []
        )

        XCTAssertEqual(result.count, 1)
    }

    func test_nearbyRecentPlaces_capsResults() {
        let places = (0..<10).map {
            place(name: "P\($0)", lat: 51.5125 + Double($0) * 0.0001, lon: -0.1240)
        }

        let result = LocationDetailPOIPolicy.nearbyRecentPlaces(
            from: places,
            viewportCenter: Self.center,
            halfSpanMeters: 5_000,
            excluding: []
        )

        XCTAssertEqual(result.count, LocationDetailPOIPolicy.recentPlacesCap)
    }

    func test_nearbyRecentPlaces_emptyWhenViewportUnknown() {
        let result = LocationDetailPOIPolicy.nearbyRecentPlaces(
            from: [place(name: "Anything", lat: 51.5125, lon: -0.1240)],
            viewportCenter: Self.center,
            halfSpanMeters: 0,
            excluding: []
        )

        XCTAssertTrue(result.isEmpty)
    }

    func test_nearbyRecentPlaces_fallsBackToAddressWhenPlaceIsUnnamed() {
        // Two unnamed pins on the same block must stay distinct.
        let a = place(name: nil, lat: 51.5125, lon: -0.1240, address: "1 Test St")
        let b = place(name: nil, lat: 51.5125, lon: -0.1240, address: "2 Test St")

        let result = LocationDetailPOIPolicy.nearbyRecentPlaces(
            from: [a, b],
            viewportCenter: Self.center,
            halfSpanMeters: 800,
            excluding: []
        )

        XCTAssertEqual(result.count, 2)
    }
}

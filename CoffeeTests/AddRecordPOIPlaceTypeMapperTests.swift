import XCTest
@testable import Coffee

/// Coverage for `AddRecordPOIPlaceTypeMapper` — pure mapper used by
/// the C96 auto-detect path and the manual-pick `select()` flow on
/// `LocationDetailMapViewModel`. Two surfaces:
/// 1. `placeTypeID(for:)` — POI category → bundled catalog id.
/// 2. `snappedPOI(from:pin:)` — closest-within-radius helper.
final class AddRecordPOIPlaceTypeMapperTests: XCTestCase {

    // MARK: - placeTypeID(for:)

    func test_placeTypeID_cafe_mapsToCafeID() {
        XCTAssertEqual(
            AddRecordPOIPlaceTypeMapper.placeTypeID(for: .cafe),
            "cafe"
        )
    }

    /// Bakery folds onto `"cafe"` because the bundled catalog has no
    /// dedicated bakery entry — `Le Pain Quotidien` reads as a
    /// coffee-adjacent venue in the user's mental model.
    func test_placeTypeID_bakery_mapsToCafeID() {
        XCTAssertEqual(
            AddRecordPOIPlaceTypeMapper.placeTypeID(for: .bakery),
            "cafe"
        )
    }

    func test_placeTypeID_other_mapsToFallbackID() {
        XCTAssertEqual(
            AddRecordPOIPlaceTypeMapper.placeTypeID(for: .other),
            AddRecordPOIPlaceTypeMapper.fallbackPlaceTypeID
        )
    }

    func test_fallbackPlaceTypeID_isOther() {
        // Pinning the contract — production callsites read this
        // constant instead of inlining `"other"`, so a future
        // catalog rename only needs to touch the one place.
        XCTAssertEqual(AddRecordPOIPlaceTypeMapper.fallbackPlaceTypeID, "other")
    }

    // MARK: - snappedPOI(from:pin:)

    func test_snappedPOI_emptyCandidates_returnsNil() {
        let pin = Location.Coordinates(latitude: 51.5, longitude: -0.12)
        XCTAssertNil(AddRecordPOIPlaceTypeMapper.snappedPOI(from: [], pin: pin))
    }

    func test_snappedPOI_picksClosestWithinRadius() {
        let pin = Location.Coordinates(latitude: 51.5, longitude: -0.12)
        // ~5m east — well inside snap radius.
        let near = makePOI(name: "Near", category: .cafe, deltaMeters: (lat: 0, lon: 5))
        // ~25m north — also inside, but further.
        let mid = makePOI(name: "Mid", category: .bakery, deltaMeters: (lat: 25, lon: 0))
        let snapped = AddRecordPOIPlaceTypeMapper.snappedPOI(
            from: [mid, near],
            pin: pin
        )
        XCTAssertEqual(snapped?.name, "Near")
    }

    func test_snappedPOI_skipsCandidatesOutsideRadius() {
        let pin = Location.Coordinates(latitude: 51.5, longitude: -0.12)
        // ~150m away — well outside the 30m snap radius.
        let far = makePOI(name: "Far", category: .cafe, deltaMeters: (lat: 0, lon: 150))
        XCTAssertNil(
            AddRecordPOIPlaceTypeMapper.snappedPOI(from: [far], pin: pin)
        )
    }

    func test_snapRadiusMeters_matchesDetailMapPickerSnap() {
        // Auto-detect snap and detail-map snap share a constant —
        // documented in the helper. If someone bumps one, this test
        // reminds them to bump the other so the two flows agree on
        // "this coordinate is a Starbucks".
        XCTAssertEqual(
            AddRecordPOIPlaceTypeMapper.snapRadiusMeters,
            LocationDetailMapViewModel.poiSnapRadiusMeters
        )
    }

    // MARK: - Fixtures

    private func makePOI(
        name: String,
        category: Location.NearbyPOI.Category,
        deltaMeters: (lat: Double, lon: Double)
    ) -> Location.NearbyPOI {
        // ~111_320 m per degree of latitude, ~70_000 m per degree of
        // longitude at 51.5° N. Close enough for radius-band tests
        // — we don't care about millimetres.
        let baseLat = 51.5
        let baseLon = -0.12
        let lat = baseLat + deltaMeters.lat / 111_320
        let lon = baseLon + deltaMeters.lon / 70_000
        return Location.NearbyPOI(
            name: name,
            category: category,
            coordinates: Location.Coordinates(latitude: lat, longitude: lon),
            address: "test"
        )
    }
}

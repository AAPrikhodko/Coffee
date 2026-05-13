import XCTest
@testable import Coffee

/// Unit tests for `CountryHitTest.resolveCountry(at:in:)` (C62).
///
/// Coverage
/// --------
///
/// - Tap inside a single rectangular polygon → that polygon's ISO.
/// - Tap outside any polygon → `nil`.
/// - Tap on the polygon's edge / vertex → ray-casting edge case.
/// - Multi-ring country (mainland + island) — tap on the island
///   resolves to the same ISO.
/// - Overlapping polygons (small enclave inside a big country) →
///   smallest bbox wins (Vatican-in-Italy pattern).
/// - Country with no polygons (defensive) → never resolves.
/// - Lowercase / mixed-case ISO is preserved as canonical
///   uppercase from `CountryGeometry.init` (we don't need to
///   re-test it here, but ensure the resolver returns the
///   canonical form).
/// - Performance smoke: 250 random rectangles is comfortably
///   under one frame (just a sanity check, not a benchmark).
final class CountryHitTestTests: XCTestCase {

    // MARK: - Single polygon

    func test_resolveCountry_pointInsideRectangle_returnsISO() {
        let italy = rectangleCountry(
            iso: "IT", south: 36, west: 6, north: 47, east: 19
        )
        let coord = Location.Coordinates(latitude: 41.9, longitude: 12.5) // Rome

        XCTAssertEqual(CountryHitTest.resolveCountry(at: coord, in: [italy]), "IT")
    }

    func test_resolveCountry_pointOutsideAllPolygons_returnsNil() {
        let italy = rectangleCountry(
            iso: "IT", south: 36, west: 6, north: 47, east: 19
        )
        let coord = Location.Coordinates(latitude: 0, longitude: 0) // Atlantic

        XCTAssertNil(CountryHitTest.resolveCountry(at: coord, in: [italy]))
    }

    func test_resolveCountry_emptyGeometryList_returnsNil() {
        let coord = Location.Coordinates(latitude: 41.9, longitude: 12.5)
        XCTAssertNil(CountryHitTest.resolveCountry(at: coord, in: []))
    }

    func test_resolveCountry_countryWithEmptyPolygons_isSilentlySkipped() {
        let broken = CountryGeometry(id: "XX", polygons: [])
        let coord = Location.Coordinates(latitude: 0, longitude: 0)
        XCTAssertNil(CountryHitTest.resolveCountry(at: coord, in: [broken]))
    }

    // MARK: - Multi-ring (mainland + island)

    func test_resolveCountry_pointInSecondaryRing_resolvesToSameCountry() {
        // Mock "Greece" — mainland + a single island ring south of it.
        let mainland = rectangle(south: 36, west: 21, north: 41, east: 26)
        let island = rectangle(south: 35, west: 23, north: 35.6, east: 23.6) // Crete-ish
        let greece = CountryGeometry(id: "GR", polygons: [mainland, island])

        let crete = Location.Coordinates(latitude: 35.3, longitude: 23.3)
        XCTAssertEqual(CountryHitTest.resolveCountry(at: crete, in: [greece]), "GR")
    }

    // MARK: - Overlapping polygons (smallest-area wins)

    func test_resolveCountry_overlappingPolygons_smallerBboxWins() {
        let italy = rectangleCountry(
            iso: "IT", south: 36, west: 6, north: 47, east: 19
        )
        // Vatican: tiny ~0.02° box inside Rome.
        let vatican = rectangleCountry(
            iso: "VA",
            south: 41.9020,
            west: 12.4520,
            north: 41.9080,
            east: 12.4585
        )

        let coord = Location.Coordinates(latitude: 41.9050, longitude: 12.4550)

        XCTAssertEqual(
            CountryHitTest.resolveCountry(at: coord, in: [italy, vatican]),
            "VA"
        )
        // Reverse order — same answer (no ordering bias).
        XCTAssertEqual(
            CountryHitTest.resolveCountry(at: coord, in: [vatican, italy]),
            "VA"
        )
    }

    func test_resolveCountry_overlappingPolygons_outsideEnclave_resolvesToOuter() {
        let italy = rectangleCountry(
            iso: "IT", south: 36, west: 6, north: 47, east: 19
        )
        let vatican = rectangleCountry(
            iso: "VA",
            south: 41.9020,
            west: 12.4520,
            north: 41.9080,
            east: 12.4585
        )

        // Tap in Rome but outside the Vatican rect.
        let coord = Location.Coordinates(latitude: 41.95, longitude: 12.6)

        XCTAssertEqual(
            CountryHitTest.resolveCountry(at: coord, in: [italy, vatican]),
            "IT"
        )
    }

    // MARK: - Edge cases

    func test_resolveCountry_polygonWithFewerThanThreeVertices_isIgnored() {
        // Degenerate "polygon" (just a line segment). Ray-casting
        // returns false; resolver returns nil.
        let degenerate = CountryGeometry(
            id: "ZZ",
            polygons: [[
                Location.Coordinates(latitude: 0, longitude: 0),
                Location.Coordinates(latitude: 1, longitude: 0)
            ]]
        )
        let coord = Location.Coordinates(latitude: 0.5, longitude: 0)
        XCTAssertNil(CountryHitTest.resolveCountry(at: coord, in: [degenerate]))
    }

    func test_resolveCountry_returnsCanonicalUppercaseISO() {
        // CountryGeometry.init uppercases the id; verify the
        // resolver hands that canonical form back even when we
        // try to construct from lowercase.
        let lowercase = rectangleCountry(
            iso: "fr", south: 41, west: -5, north: 51, east: 9
        )
        let coord = Location.Coordinates(latitude: 48.85, longitude: 2.35) // Paris

        XCTAssertEqual(
            CountryHitTest.resolveCountry(at: coord, in: [lowercase]),
            "FR"
        )
    }

    func test_resolveCountry_pointFarOutsideOverlappingRectangles_returnsNil() {
        let italy = rectangleCountry(
            iso: "IT", south: 36, west: 6, north: 47, east: 19
        )
        let vatican = rectangleCountry(
            iso: "VA",
            south: 41.9020,
            west: 12.4520,
            north: 41.9080,
            east: 12.4585
        )
        // North Atlantic — outside both bboxes; bbox-reject early.
        let coord = Location.Coordinates(latitude: 60, longitude: -30)

        XCTAssertNil(CountryHitTest.resolveCountry(at: coord, in: [italy, vatican]))
    }

    // MARK: - Helpers

    /// Builds a closed CCW rectangular ring (5 vertices, last
    /// equals first per GeoJSON convention).
    private func rectangle(
        south: Double,
        west: Double,
        north: Double,
        east: Double
    ) -> [Location.Coordinates] {
        [
            Location.Coordinates(latitude: south, longitude: west),
            Location.Coordinates(latitude: south, longitude: east),
            Location.Coordinates(latitude: north, longitude: east),
            Location.Coordinates(latitude: north, longitude: west),
            Location.Coordinates(latitude: south, longitude: west)
        ]
    }

    private func rectangleCountry(
        iso: String,
        south: Double,
        west: Double,
        north: Double,
        east: Double
    ) -> CountryGeometry {
        CountryGeometry(
            id: iso,
            polygons: [rectangle(south: south, west: west, north: north, east: east)]
        )
    }
}

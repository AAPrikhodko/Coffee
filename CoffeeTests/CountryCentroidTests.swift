import XCTest
@testable import Coffee

/// Unit tests for `CountryCentroid.boundingBoxCenter(of:)` (C65c —
/// D-C65c.2).
///
/// The function powers the AddRecord prefill camera anchor when
/// the user taps "Add coffee in {Country}" on the unvisited
/// country sheet. We don't need pinpoint accuracy here (the
/// user pans the map manually), so the tests assert the
/// algorithm's contract — largest-ring wins, bbox geometry is
/// correct, malformed input degrades to `nil` — rather than
/// exact metres.
final class CountryCentroidTests: XCTestCase {

    // MARK: - Single ring

    func test_singleRectangle_returnsCenter() {
        let geometry = rectangleCountry(
            iso: "IT", south: 36, west: 6, north: 47, east: 19
        )
        let center = CountryCentroid.boundingBoxCenter(of: geometry)
        XCTAssertNotNil(center)
        XCTAssertEqual(center?.latitude ?? 0, 41.5, accuracy: 0.0001)
        XCTAssertEqual(center?.longitude ?? 0, 12.5, accuracy: 0.0001)
    }

    func test_singleSmallRing_returnsCenter() {
        // Vatican-sized 0.02° square around Rome.
        let geometry = rectangleCountry(
            iso: "VA", south: 41.9, west: 12.45, north: 41.92, east: 12.47
        )
        let center = CountryCentroid.boundingBoxCenter(of: geometry)
        XCTAssertEqual(center?.latitude ?? 0, 41.91, accuracy: 0.0001)
        XCTAssertEqual(center?.longitude ?? 0, 12.46, accuracy: 0.0001)
    }

    // MARK: - Multi-ring countries

    func test_multipleRings_largestWins_ignoresOverseasSpecks() {
        // Mainland France — 11° wide ring (a lot of vertices via
        // a denser perimeter) — and a tiny "Réunion" speck.
        let mainland = denseRectangleRing(
            south: 42, west: -5, north: 51, east: 8, samples: 60
        )
        let reunion = denseRectangleRing(
            south: -21.4, west: 55.2, north: -20.9, east: 55.8, samples: 8
        )
        let geometry = CountryGeometry(id: "FR", polygons: [reunion, mainland])

        let center = CountryCentroid.boundingBoxCenter(of: geometry)
        XCTAssertNotNil(center)
        // Centre of mainland (1.5 lat / 1.5 lon).
        XCTAssertEqual(center?.latitude ?? 0, 46.5, accuracy: 0.0001)
        XCTAssertEqual(center?.longitude ?? 0, 1.5, accuracy: 0.0001)
        // Defensive: must not be anywhere near Réunion.
        XCTAssertGreaterThan(center?.latitude ?? -100, 0)
    }

    // MARK: - Degenerate / malformed input

    func test_emptyPolygons_returnsNil() {
        let geometry = CountryGeometry(id: "XX", polygons: [])
        XCTAssertNil(CountryCentroid.boundingBoxCenter(of: geometry))
    }

    func test_emptyRing_returnsNil() {
        let geometry = CountryGeometry(id: "XX", polygons: [[]])
        XCTAssertNil(CountryCentroid.boundingBoxCenter(of: geometry))
    }

    // MARK: - Sanity: real-world bbox shapes

    func test_chileLikeNarrowSlice_returnsCenter() {
        // Chile-shaped narrow north-south country.
        let geometry = rectangleCountry(
            iso: "CL", south: -56, west: -76, north: -17, east: -66
        )
        let center = CountryCentroid.boundingBoxCenter(of: geometry)
        XCTAssertEqual(center?.latitude ?? 0, -36.5, accuracy: 0.0001)
        XCTAssertEqual(center?.longitude ?? 0, -71, accuracy: 0.0001)
    }

    // MARK: - Helpers

    private func rectangleCountry(
        iso: String,
        south: Double, west: Double, north: Double, east: Double
    ) -> CountryGeometry {
        let ring: [Location.Coordinates] = [
            .init(latitude: south, longitude: west),
            .init(latitude: north, longitude: west),
            .init(latitude: north, longitude: east),
            .init(latitude: south, longitude: east),
            .init(latitude: south, longitude: west)
        ]
        return CountryGeometry(id: iso, polygons: [ring])
    }

    /// Builds a rectangular ring with N points along each edge so
    /// `largest` selection (max vertex count) can pick the right
    /// ring in `test_multipleRings_largestWins_*`.
    private func denseRectangleRing(
        south: Double, west: Double, north: Double, east: Double,
        samples: Int
    ) -> [Location.Coordinates] {
        let stepLat = (north - south) / Double(samples)
        let stepLon = (east - west) / Double(samples)
        var ring: [Location.Coordinates] = []
        for i in 0...samples {
            ring.append(.init(latitude: south, longitude: west + Double(i) * stepLon))
        }
        for i in 1...samples {
            ring.append(.init(latitude: south + Double(i) * stepLat, longitude: east))
        }
        for i in 1...samples {
            ring.append(.init(latitude: north, longitude: east - Double(i) * stepLon))
        }
        for i in 1...samples {
            ring.append(.init(latitude: north - Double(i) * stepLat, longitude: west))
        }
        return ring
    }
}

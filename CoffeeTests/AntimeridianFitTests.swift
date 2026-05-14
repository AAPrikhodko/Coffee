import XCTest
import MapKit
@testable import Coffee

/// Unit tests for `AntimeridianFit.boundingRect(for:)` (C64
/// polish v2). The view-side camera-fit is purely visual; this
/// pure-core function is the one whose behaviour we can pin
/// without booting a SwiftUI host.
///
/// What we test
/// ------------
///
/// - Empty / single-point edge cases (no crashes, sensible
///   output).
/// - **Non-wrap** case (USA mainland + Alaska + Hawaii): the
///   bounding rect width matches the longitude span.
/// - **Wrap** case (Russia across the antimeridian): the
///   bounding rect's width is the *short* arc (~160°), not the
///   naïve "almost the whole world" the previous union approach
///   produced. Encoded as `origin.x + width > worldWidth`.
/// - Tight cluster (Vatican-style): tiny rect centred on the
///   coordinates.
final class AntimeridianFitTests: XCTestCase {

    private func coord(_ lat: Double, _ lon: Double) -> Location.Coordinates {
        Location.Coordinates(latitude: lat, longitude: lon)
    }

    // MARK: - Empty / single

    func test_empty_returnsNil() {
        XCTAssertNil(AntimeridianFit.boundingRect(for: []))
    }

    func test_singleCoordinate_returnsZeroSizeRectAtPoint() {
        let rect = AntimeridianFit.boundingRect(for: [coord(41.9, 12.5)])
        XCTAssertNotNil(rect)
        XCTAssertEqual(rect!.size.width, 0, accuracy: 0.001)
        XCTAssertEqual(rect!.size.height, 0, accuracy: 0.001)

        // Origin must project back to the source coordinate.
        let origin = rect!.origin
        XCTAssertEqual(origin.x,
                       MKMapPoint(CLLocationCoordinate2D(latitude: 0, longitude: 12.5)).x,
                       accuracy: 1.0)
    }

    // MARK: - Non-wrap

    func test_USA_mainlandAlaskaHawaii_doesNotWrap() {
        // All longitudes negative ([-160, -65]); the largest gap
        // is the wrap-gap (going east from -65 across 0 / Europe
        // / Asia back to -160 = ~265°), so the algorithm picks
        // the contiguous [-160, -65] arc as the bounding span.
        let coords = [
            coord(21.3, -157.8),  // Honolulu
            coord(61.2, -149.9),  // Anchorage
            coord(40.7, -74.0),   // New York
            coord(34.0, -118.2)   // Los Angeles
        ]
        let rect = AntimeridianFit.boundingRect(for: coords)!

        // Non-wrapping rect: origin.x + width must stay within
        // the world width.
        XCTAssertLessThanOrEqual(
            rect.origin.x + rect.size.width,
            MKMapSize.world.width + 1.0,
            "USA mainland + Alaska + Hawaii must NOT wrap antimeridian"
        )

        // Width should match the lon span: ~83° = ~23% of world.
        let expectedFraction = (-74.0 - (-157.8)) / 360.0
        let actualFraction = rect.size.width / MKMapSize.world.width
        XCTAssertEqual(actualFraction, expectedFraction, accuracy: 0.005)
    }

    // MARK: - Wrap (the bug we're fixing)

    func test_Russia_crossesAntimeridian_choosesShortArc() {
        // Russia's longitudes span from ~20° (Kaliningrad) to
        // ~+180° (Chukotka mainland) and into ~-170° (Diomede
        // islands across the antimeridian). The naïve "min/max
        // of raw longitudes" approach reports a span from -170°
        // to +180° = 350° = "the whole world minus 10°", which
        // is the bug we're fixing — the camera then zooms out to
        // see the planet, and you get Western Europe + a sliver
        // of Russia.
        //
        // The largest-gap algorithm picks the **short arc** ~190°
        // wide (from +20° → +180° → wrap → -170°), which is the
        // actual extent of Russia.
        let coords = [
            coord(54.7, 20.5),    // Kaliningrad
            coord(55.7, 37.6),    // Moscow
            coord(60.0, 60.0),    // Yekaterinburg-ish
            coord(65.0, 120.0),   // Yakutia
            coord(64.0, 178.0),   // Anadyr
            coord(65.5, -170.0)   // Diomede
        ]
        let rect = AntimeridianFit.boundingRect(for: coords)!

        // Wrap-encoded rect: origin.x + width > worldWidth.
        XCTAssertGreaterThan(
            rect.origin.x + rect.size.width,
            MKMapSize.world.width,
            "Russia must use the antimeridian-wrapping rect form"
        )

        // Width should be ~190° = ~53% of world (NOT ~350° that
        // the naïve union would produce).
        let widthFraction = rect.size.width / MKMapSize.world.width
        XCTAssertGreaterThan(widthFraction, 0.40,
                             "Short arc must include all of Russia's longitudes")
        XCTAssertLessThan(widthFraction, 0.65,
                          "Short arc must NOT degenerate to ~the whole world")
    }

    // MARK: - Tight cluster (Vatican-style)

    func test_tightCluster_returnsSmallRect() {
        // Three points within ~500m of each other → a tight rect
        // sized to that span.
        let coords = [
            coord(41.9022, 12.4533),  // Vatican
            coord(41.9011, 12.4540),
            coord(41.9018, 12.4528)
        ]
        let rect = AntimeridianFit.boundingRect(for: coords)!

        // Span should be < 1° in both axes (well below it actually).
        let widthDegrees = rect.size.width / MKMapSize.world.width * 360.0
        XCTAssertLessThan(widthDegrees, 0.05)

        // Non-wrapping.
        XCTAssertLessThanOrEqual(
            rect.origin.x + rect.size.width,
            MKMapSize.world.width + 1.0
        )
    }

    // MARK: - Two coordinates on antipode

    func test_twoAntipodalCoords_picksEastArc() {
        // Two points 180° apart — both arcs are equally valid
        // (180° each). The algorithm picks the east-going arc
        // starting at the second-sorted longitude. We just verify
        // the result is well-formed (non-nil, finite size).
        let coords = [
            coord(0, -90),
            coord(0,  90)
        ]
        let rect = AntimeridianFit.boundingRect(for: coords)!
        XCTAssertGreaterThan(rect.size.width, 0)
        XCTAssertEqual(rect.size.height, 0, accuracy: 0.001)
    }

    // MARK: - Latitude bounds (independent of longitude wrap)

    func test_latitudeBounds_correctRegardlessOfWrap() {
        // A wrap-case set with latitudes spread across multiple
        // values — verify min/max latitude both make it into the
        // rect's vertical extent.
        let coords = [
            coord(54.0, 20.0),
            coord(82.0, 60.0),  // northern point
            coord(40.0, 178.0), // southern point
            coord(65.0, -170.0)
        ]
        let rect = AntimeridianFit.boundingRect(for: coords)!

        let topY = MKMapPoint(
            CLLocationCoordinate2D(latitude: 82.0, longitude: 0)
        ).y
        let bottomY = MKMapPoint(
            CLLocationCoordinate2D(latitude: 40.0, longitude: 0)
        ).y

        XCTAssertEqual(rect.origin.y, topY, accuracy: 100.0)
        XCTAssertEqual(rect.size.height, bottomY - topY, accuracy: 100.0)
    }
}

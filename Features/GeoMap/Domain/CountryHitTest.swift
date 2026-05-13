import Foundation

/// Pure-core point-in-polygon hit test for the GeoMap Countries
/// mode (C62).
///
/// Why a domain helper (and not inline in `CountriesMapView`)
/// ---------------------------------------------------------
///
/// - **Testable.** SwiftUI `Map` + `MapReader` is hard to spin up
///   in `XCTest`, but ray-casting over `[Location.Coordinates]`
///   rings is a deterministic pure function — `CountryHitTest`
///   tests run in milliseconds without Map / MKKit at all.
/// - **Reusable.** Future: a CSV-import wizard that snaps a
///   user-typed pair of coordinates onto a known ISO needs the
///   same primitive; living next to the domain keeps it
///   discoverable.
/// - **D-C62.1 confirmed.** Tap detection stays inside SwiftUI
///   (`MapReader { reader.convert(p, from: .local) }`) — we don't
///   re-architect `CountriesMapView` into a UIKit bridge just to
///   add `MKPolygonRenderer.path?.contains(_:)`.
///
/// What this is NOT
/// ----------------
///
/// - Not a high-performance spatial index. We iterate every
///   country on every tap (O(N_countries × avg_vertices)). With
///   the bundled NE 50m at ~94K total vertices this is ~1ms on
///   iPhone — comfortably under one frame for a single tap. If
///   we ever need batch hit-testing (e.g. tap-and-drag selection,
///   density-based clustering) we'd add an R-tree; today it's
///   unjustified.
/// - Not antimeridian-aware. The bundled NE 50m dataset already
///   splits multipart countries (Russia, US, Fiji) into sub-rings
///   that each stay within `[-180, 180]`, so naive lat/lon
///   ray-casting works. If we ever ship a dataset that crosses
///   the dateline in a single ring, the test would need to do
///   the same `MKMapPoint` projection trick `applyInitialCamera()`
///   uses for camera fitting.
public enum CountryHitTest {

    /// Returns the ISO 3166-1 alpha-2 (uppercased) of the country
    /// the `coordinate` falls inside, or `nil` if the tap landed
    /// in open ocean / unmapped territory.
    ///
    /// Tie-breaking (D-C62.2): when a coordinate is technically
    /// inside more than one polygon (Vatican inside Italy,
    /// Lesotho inside South Africa, San Marino inside Italy), we
    /// pick the country with the **smallest bounding-box area**.
    /// This matches map-app convention (a tap on Vatican city
    /// resolves to VA, not IT) and falls out of geometry alone —
    /// no per-country priority table to maintain.
    ///
    /// Bounding-box area, not actual polygon area, because:
    /// 1. It's O(N_vertices) for the bbox cache vs O(N²) for
    ///    proper polygon area, and the answer is identical for
    ///    every realistic enclave/exclave we care about.
    /// 2. The tie cases only matter at small countries (< 1°
    ///    span); bbox is a tight enough proxy at that scale.
    public static func resolveCountry(
        at coordinate: Location.Coordinates,
        in geometries: [CountryGeometry]
    ) -> String? {
        var bestISO: String?
        var bestArea: Double = .infinity

        for country in geometries {
            // Cheap reject by overall bbox first — most countries
            // are immediately disqualified for a given tap, and
            // computing the union of per-ring bboxes is the only
            // way to know the country's overall span anyway.
            let bbox = boundingBox(of: country.polygons)
            guard contains(coord: coordinate, in: bbox) else { continue }

            // Now run ray-casting on each ring; first ring that
            // contains the point wins for *this* country (we're
            // not looking for the smallest ring — interior rings
            // are dropped at parse time, so every ring is an
            // outer boundary).
            let containedByRing = country.polygons.contains { ring in
                rayCastContains(coord: coordinate, ring: ring)
            }
            guard containedByRing else { continue }

            // Tie-break: keep the country with the smallest bbox
            // area. Vatican (≈ 0.01° × 0.01° = 1e-4 sq-deg) wins
            // over Italy (≈ 11° × 11° = 121 sq-deg).
            let area = bboxArea(of: bbox)
            if area < bestArea {
                bestArea = area
                bestISO = country.id
            }
        }

        return bestISO
    }

    // MARK: - Ray casting

    /// Standard even-odd ray-casting test: shoot a horizontal
    /// ray from `coord` to the east and count how many ring
    /// edges it crosses. Odd → inside, even → outside.
    ///
    /// Treats the input ring as closed (the first/last vertex
    /// equality is GeoJSON convention; the loop wraps i ↔ i-1
    /// regardless, so an open-coded ring works too).
    ///
    /// `[Location.Coordinates]` carries `(latitude, longitude)`
    /// in degrees. We treat them as flat 2D points — fine for
    /// the country-tap UX (the entire country is in one
    /// hemisphere at the zoom levels users tap at). For the
    /// antimeridian caveat see the type doc.
    private static func rayCastContains(
        coord: Location.Coordinates,
        ring: [Location.Coordinates]
    ) -> Bool {
        guard ring.count >= 3 else { return false }

        let x = coord.longitude
        let y = coord.latitude
        var inside = false

        var j = ring.count - 1
        for i in 0..<ring.count {
            let xi = ring[i].longitude
            let yi = ring[i].latitude
            let xj = ring[j].longitude
            let yj = ring[j].latitude

            // Edge (i,j) straddles the horizontal ray at y?
            let straddles = (yi > y) != (yj > y)
            if straddles {
                // x of intersection of edge with horizontal y-line.
                // Guard against degenerate horizontal edges
                // (yi == yj) — the `straddles` check already
                // rules them out, so the divisor is safe.
                let xIntersect = (xj - xi) * (y - yi) / (yj - yi) + xi
                if x < xIntersect {
                    inside.toggle()
                }
            }
            j = i
        }
        return inside
    }

    // MARK: - Bounding box

    /// Inclusive `(minLat, minLon, maxLat, maxLon)`. `nil` for
    /// empty input — the caller treats that as "country has no
    /// renderable rings", which won't happen with a well-formed
    /// dataset but stays safe.
    private struct BoundingBox {
        let minLat: Double
        let minLon: Double
        let maxLat: Double
        let maxLon: Double
    }

    private static func boundingBox(of rings: [[Location.Coordinates]]) -> BoundingBox {
        var minLat = Double.infinity
        var minLon = Double.infinity
        var maxLat = -Double.infinity
        var maxLon = -Double.infinity

        for ring in rings {
            for coord in ring {
                if coord.latitude < minLat { minLat = coord.latitude }
                if coord.latitude > maxLat { maxLat = coord.latitude }
                if coord.longitude < minLon { minLon = coord.longitude }
                if coord.longitude > maxLon { maxLon = coord.longitude }
            }
        }

        // Empty input → return a "miss everything" box. The
        // contains-check below will return false for any tap,
        // so this country is silently skipped.
        if minLat == .infinity {
            return BoundingBox(minLat: 0, minLon: 0, maxLat: 0, maxLon: 0)
        }
        return BoundingBox(minLat: minLat, minLon: minLon, maxLat: maxLat, maxLon: maxLon)
    }

    private static func contains(coord: Location.Coordinates, in bbox: BoundingBox) -> Bool {
        coord.latitude >= bbox.minLat
            && coord.latitude <= bbox.maxLat
            && coord.longitude >= bbox.minLon
            && coord.longitude <= bbox.maxLon
    }

    private static func bboxArea(of bbox: BoundingBox) -> Double {
        let dx = bbox.maxLon - bbox.minLon
        let dy = bbox.maxLat - bbox.minLat
        // Negative deltas (empty input fallback) → area 0, which
        // would *win* the tie-break and wreck things. Clamp to
        // a value that loses against any real country.
        guard dx > 0, dy > 0 else { return .infinity }
        return dx * dy
    }
}

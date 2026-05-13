import Foundation
import MapKit

/// Bundled-resource implementation of `CountryGeometryRepository`
/// (C61). Reads the slimmed Natural Earth 50m polygon set out of
/// `Features/GeoMap/Resources/ne_50m_admin_0_countries.geojson`,
/// resolves ISO codes via `ISOOverridesCatalog`, and caches the
/// parsed result for the lifetime of the repository instance.
///
/// Why 50m (and not 110m)
/// ----------------------
///
/// **C61 polish v1 (2026-05-13)** — ship 50m instead of the 110m
/// we started with. 110m (~10K vertices) is "world overview"
/// scale: at iPhone-screen-size country borders look blocky and
/// don't line up with Apple Maps' high-resolution coastline base
/// layer (Norway loses fjords, Greece loses islands, the UK
/// becomes a smooth oval). 50m (~94K vertices, **9× more
/// detail**) is the resolution Natural Earth recommends for
/// "country-scale" maps — borders snap exactly to Apple's
/// coastline, which is the whole point of the heatmap overlay.
/// Slim'd + coordinate-rounded (5 decimals = ~1 m precision)
/// fits the bundle in ~2 MB, parsing stays under 100 ms on
/// first load, and the load is lazy so it never hits app
/// launch.
///
/// Why "bundled + lazy + cached"
/// -----------------------------
///
/// 1. **Bundled**: shipping a static ~2 MB JSON keeps cold-start
///    deterministic — no network hop, no Firebase Storage
///    round-trip. Natural Earth is the canonical world boundary
///    dataset Apple Maps itself uses for low-zoom land masses,
///    so visual parity with the rest of the OS is automatic.
///
/// 2. **Lazy**: parsing happens on the first `loadAll()` call, not
///    in `init()`. The Countries tab is one of two map modes — many
///    sessions never open it. Keeping the work behind the first
///    call means launching into Locations costs zero.
///
/// 3. **Cached**: subsequent `loadAll()` calls return the same
///    array. The Countries view layer can call `loadAll()` on every
///    `.task` without re-hitting `MKGeoJSONDecoder` (which is the
///    expensive 30-50 ms part). The cache is **per-instance**, not
///    a global static, so unit tests instantiate a fresh repo and
///    don't see stale state from prior runs.
///
/// Why `actor`
/// -----------
///
/// `loadAll()` is the only mutating entry point. We need:
///
/// - **Single-shot parsing** even when called concurrently from
///   multiple `.task`s (e.g. preview + live view). An actor's
///   serialised execution gives this for free without an explicit
///   lock.
/// - **`Sendable` conformance** — `CountryGeometryRepository` is
///   `Sendable` for cross-actor use, and Apple's
///   `Sendable`-by-default rule for actors satisfies that without
///   `@unchecked`.
public actor NaturalEarthCountryRepository: CountryGeometryRepository {

    /// Bundle the JSON ships in. Defaults to `Bundle.main` for the
    /// shipped app; tests inject `Bundle(for: Self.self)` so they
    /// resolve against the test target's copy of the resource.
    private let bundle: Bundle

    /// Resource basename (without extension). Externalised so a
    /// future migration to a different polygon resolution (e.g.
    /// `ne_10m` for desktop-grade detail) is a one-line change.
    private let resourceName: String

    /// Resource extension. Natural Earth ships as `.geojson`
    /// (the IETF media-type-aligned suffix). Xcode treats it as
    /// a generic resource on synchronized folders.
    private let resourceExtension: String

    /// Memoised result of the first successful parse. Subsequent
    /// `loadAll()` calls return this directly.
    private var cached: [CountryGeometry]?

    /// Single in-flight parse task — prevents two concurrent
    /// `loadAll()` callers from each spawning a parse. The actor
    /// already serialises method entry; this gives us **shared
    /// pending work** so the second caller awaits the first
    /// caller's result rather than starting fresh after entry.
    private var pendingTask: Task<[CountryGeometry], Error>?

    public init(
        bundle: Bundle = .main,
        resourceName: String = "ne_50m_admin_0_countries",
        resourceExtension: String = "geojson"
    ) {
        self.bundle = bundle
        self.resourceName = resourceName
        self.resourceExtension = resourceExtension
    }

    public func loadAll() async throws -> [CountryGeometry] {
        if let cached {
            return cached
        }
        if let pendingTask {
            return try await pendingTask.value
        }

        // Capture immutable values so the detached task isn't
        // implicitly capturing actor-isolated state.
        let bundle = self.bundle
        let name = self.resourceName
        let ext = self.resourceExtension

        let task = Task<[CountryGeometry], Error>.detached(priority: .userInitiated) {
            try Self.parseBundleResource(
                bundle: bundle,
                name: name,
                ext: ext
            )
        }
        self.pendingTask = task

        do {
            let result = try await task.value
            self.cached = result
            self.pendingTask = nil
            return result
        } catch {
            // Drop the failed task so a future call can retry —
            // a transient `MKGeoJSONDecoder` hiccup shouldn't
            // permanently poison the cache.
            self.pendingTask = nil
            throw error
        }
    }

    // MARK: - Pure decoding pipeline (testable in isolation)

    /// Loads + decodes the bundled GeoJSON into `[CountryGeometry]`.
    /// Static so tests can call it without instantiating the actor.
    /// Throws `CountryGeometryError` for the cases the protocol
    /// documents.
    static func parseBundleResource(
        bundle: Bundle,
        name: String,
        ext: String
    ) throws -> [CountryGeometry] {
        guard let url = bundle.url(forResource: name, withExtension: ext) else {
            throw CountryGeometryError.bundleResourceMissing(name: "\(name).\(ext)")
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw CountryGeometryError.decodingFailed(
                reason: "Read \(name).\(ext): \(error.localizedDescription)"
            )
        }
        return try parseGeoJSON(data: data)
    }

    /// Pure decoder: bytes → `[CountryGeometry]`. Used both by
    /// `parseBundleResource` and unit tests that want to feed
    /// hand-crafted GeoJSON snippets without bundling.
    static func parseGeoJSON(data: Data) throws -> [CountryGeometry] {
        let features: [MKGeoJSONFeature]
        do {
            features = try MKGeoJSONDecoder()
                .decode(data)
                .compactMap { $0 as? MKGeoJSONFeature }
        } catch {
            throw CountryGeometryError.decodingFailed(reason: error.localizedDescription)
        }

        var result: [CountryGeometry] = []
        result.reserveCapacity(features.count)

        for feature in features {
            // Properties payload: the slimmer pre-bundled JSON
            // carries only `iso_a2` + `admin`, but we read both
            // defensively in case a future bundle drift adds back
            // verbose Natural Earth keys (uppercase variants).
            let (rawISO, admin) = readISOAndAdmin(propertiesData: feature.properties)
            guard let iso = ISOOverridesCatalog.resolveISO(rawISO: rawISO, admin: admin) else {
                // Polygon without a resolvable ISO code — drop it.
                // Heatmap can't attach intensity to a polygon
                // it can't key into `countryAggregates`.
                continue
            }

            let polygons = extractRings(from: feature.geometry)
            guard !polygons.isEmpty else { continue }

            result.append(CountryGeometry(id: iso, polygons: polygons))
        }

        return result
    }

    /// Reads the `iso_a2` + `admin` (or uppercase variants) out of
    /// the Natural Earth properties blob. The slim bundled file
    /// uses lowercase keys; full-fat Natural Earth uses uppercase.
    /// Reading both keeps us drift-resistant.
    private static func readISOAndAdmin(propertiesData: Data?) -> (String?, String?) {
        guard let propertiesData,
              let json = try? JSONSerialization.jsonObject(with: propertiesData),
              let dict = json as? [String: Any] else {
            return (nil, nil)
        }
        let iso = (dict["iso_a2"] as? String)
            ?? (dict["ISO_A2"] as? String)
            ?? (dict["iso_a2_eh"] as? String)
            ?? (dict["ISO_A2_EH"] as? String)
        let admin = (dict["admin"] as? String)
            ?? (dict["ADMIN"] as? String)
            ?? (dict["name"] as? String)
            ?? (dict["NAME"] as? String)
        return (iso, admin)
    }

    /// Flattens MapKit's geometry array into per-ring coordinate
    /// lists. A `MKPolygon` contributes one ring (its exterior),
    /// `MKMultiPolygon` contributes one ring per sub-polygon.
    ///
    /// Interior rings (holes) — known cosmetic limitation
    /// ----------------------------------------------------
    ///
    /// 50m **does** ship holes (Lesotho inside South Africa,
    /// San Marino + Vatican inside Italy — 12 holes total in the
    /// bundled set). We **drop them on read**: SwiftUI's
    /// `MapPolygon(coordinates:)` only accepts a single ring per
    /// polygon and doesn't expose a "subtract this hole from
    /// that fill" API the way UIKit's `MKPolygon(...,
    /// interiorPolygons:)` does. The cosmetic effect at iPhone
    /// world-view zoom is invisible (Vatican is sub-pixel on
    /// the global map) and only becomes noticeable if the user
    /// zooms to country level — at which point our heatmap
    /// stops being the focus anyway. If/when we migrate
    /// `CountriesMapView` to UIKit (perf fallback plan), we'd
    /// re-read `MKPolygon.interiorPolygons` and feed them into
    /// `MKPolygonRenderer` for proper cutouts.
    private static func extractRings(
        from geometry: [any MKGeoJSONObject]
    ) -> [[Location.Coordinates]] {
        var rings: [[Location.Coordinates]] = []
        for object in geometry {
            if let polygon = object as? MKPolygon {
                rings.append(coordinates(of: polygon))
            } else if let multi = object as? MKMultiPolygon {
                for sub in multi.polygons {
                    rings.append(coordinates(of: sub))
                }
            }
            // Other GeoJSON geometry types (Point, LineString, etc.)
            // are silently skipped — Natural Earth admin-0 only
            // contains polygons, so anything else is malformed.
        }
        return rings
    }

    /// Pulls an `MKPolygon`'s exterior ring out as our domain
    /// `Location.Coordinates`. `MKPolygon` exposes its points
    /// through `points()` returning an `UnsafeMutablePointer<MKMapPoint>` —
    /// we copy into a Swift array so the result is truly value-typed
    /// and survives the polygon being deallocated.
    private static func coordinates(of polygon: MKPolygon) -> [Location.Coordinates] {
        let count = polygon.pointCount
        guard count > 0 else { return [] }
        var result: [Location.Coordinates] = []
        result.reserveCapacity(count)
        let buffer = UnsafeBufferPointer(start: polygon.points(), count: count)
        for point in buffer {
            let coord = point.coordinate
            result.append(
                Location.Coordinates(
                    latitude: coord.latitude,
                    longitude: coord.longitude
                )
            )
        }
        return result
    }
}

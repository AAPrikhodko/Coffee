import Foundation

/// One country polygon as the Countries-mode renderer needs it (C61).
///
/// We strip the source GeoJSON down to "ISO + outer ring(s) of
/// coordinates" — that's everything `MapPolygon(coordinates:)` (iOS 17)
/// needs. Properties beyond ISO (admin name, sovereignty, etc.) are
/// dropped at parse time to keep the in-memory footprint tight; if a
/// later phase needs them, we widen the struct, not the protocol.
public struct CountryGeometry: Identifiable, Equatable, Sendable {

    /// ISO 3166-1 alpha-2, uppercased. Acts as `Identifiable.id` so
    /// SwiftUI map content can diff polygons across re-renders.
    public let id: String

    /// Outer ring(s) of the country in WGS-84 (lat/lon). Most
    /// countries are a single ring; multi-polygon countries
    /// (USA + Alaska + Hawaii, Russia across the dateline, France +
    /// overseas territories) ship multiple rings, each rendered as a
    /// separate `MapPolygon`. Holes (lakes, enclaves) are dropped at
    /// the 110m simplification level — Natural Earth doesn't ship
    /// them at this resolution.
    public let polygons: [[Location.Coordinates]]

    public init(id: String, polygons: [[Location.Coordinates]]) {
        self.id = id.uppercased()
        self.polygons = polygons
    }
}

/// Loader contract for `countries.json` (Natural Earth 110m, D25).
///
/// The Phase 6 view-model (C58) calls `loadAll()` once per session
/// and caches the result. The protocol-with-default lets C57 unit
/// tests inject a mock-array repository without touching disk, and
/// C61's live implementation lazy-loads the bundled JSON on a
/// background queue.
///
/// Async, not sync, because:
///
/// 1. The bundled JSON is ~500 KB; deserialising on the main thread
///    is short but visible on cold start. Doing the work in a
///    `Task.detached` keeps the first-frame budget intact.
/// 2. Future remote-sourced country data (e.g. disputed-territory
///    overrides) plugs in without changing the call-site.
public protocol CountryGeometryRepository: Sendable {

    /// Returns every country polygon known to the repository,
    /// keyed implicitly by `CountryGeometry.id`. Throws when the
    /// underlying source is unavailable / corrupted; callers
    /// degrade to an empty Countries map (heatmap simply doesn't
    /// paint, mode pill remains usable).
    func loadAll() async throws -> [CountryGeometry]
}

/// Errors the live `NaturalEarthCountryRepository` (C61) can surface.
/// Lives in C57 next to the protocol so test mocks can throw
/// canonical cases without duplicating the enum.
public enum CountryGeometryError: Error, Equatable, Sendable {
    /// Bundle resource missing / wrong path. Should never happen in
    /// shipped builds (we fail the build if the file is missing) but
    /// keeps the contract honest in tests / dev builds.
    case bundleResourceMissing(name: String)
    /// JSON decode threw. Wraps the original `DecodingError.description`
    /// for log forensics without retaining the source object graph.
    case decodingFailed(reason: String)
}

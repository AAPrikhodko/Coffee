import Foundation

/// Static geo-domain constants the GeoMap surfaces depend on.
///
/// Currently a single value, kept in its own type so that future
/// constants (timezone caps, max polygon density, region lists)
/// have an obvious home next to the rest of the GeoMap domain.
public enum GeoConstants {

    /// Number used as the denominator for the GeoStats "world
    /// coverage" line ("X of 195 countries"). Pinned to **193 UN
    /// member states + 2 observer states (Vatican, Palestine) =
    /// 195** — the most widely-recognised "how many countries
    /// exist" answer (Wikipedia, BBC, CIA Factbook all converge
    /// on this number). Not the count of features in our
    /// Natural Earth dataset (233, includes dependencies and
    /// contested territories) because the user-facing semantics
    /// is "sovereign countries", not "polygons in our map data".
    ///
    /// Static constant rather than a runtime count so that:
    ///
    /// 1. Switching the bundled GeoJSON dataset later (e.g. to a
    ///    higher-resolution release of Natural Earth that adds
    ///    or removes minor disputed territories) doesn't shimmy
    ///    the user's "X of 195" headline.
    /// 2. The VM doesn't have to load the polygon repository
    ///    just to compute a denominator — keeps the GeoStats
    ///    sheet decoupled from `CountryGeometryRepository`.
    public static let totalCountries: Int = 195
}

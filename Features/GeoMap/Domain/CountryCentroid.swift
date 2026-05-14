import Foundation

/// Pure-core helpers that turn a `CountryGeometry` into a single
/// representative `Location.Coordinates` for the AddRecord prefill
/// camera anchor (C65c, D-C65c.2).
///
/// Why this lives here, not on `CountryGeometry`
/// ---------------------------------------------
///
/// Keeping it as a free `enum`-namespaced function instead of a
/// computed property on the model:
///
/// 1. **Pure-core, view-agnostic.** No SwiftUI / MapKit imports —
///    runs in unit tests under `swift test` without simulator
///    overhead.
/// 2. **One concern per type.** `CountryGeometry` stays a dumb
///    value type (id + rings); centroid logic is a derived
///    computation that's only used by C65c's prefill flow. Other
///    consumers (Countries-mode renderer, hit-test) don't care.
/// 3. **Easy to evolve.** If we ever swap bbox-centre for
///    area-weighted polygon centroid, or ship a precomputed
///    centroids catalog, the API surface (`boundingBoxCenter(of:)`)
///    can stay or get a sibling without touching the model.
public enum CountryCentroid {

    /// Bounding-box centre of the country's **largest polygon
    /// ring**, i.e. roughly "where is the mainland?".
    ///
    /// Used to pre-position the AddRecord embedded place-picker
    /// map when the user taps "Add coffee in {Country}" from the
    /// unvisited country sheet (C65c). The user can still pan
    /// the map to their actual coffee spot — the centroid is
    /// just a useful starting camera, not a committed location.
    ///
    /// Algorithm
    /// ---------
    ///
    /// 1. Pick the ring with the most vertices. Countries with
    ///    overseas territories (France + French Guiana + Réunion +
    ///    Mayotte + …) ship a tiny mainland polygon plus far-flung
    ///    specks. Naïve bbox over **all** rings drops the camera
    ///    in the middle of the Atlantic — the largest ring is the
    ///    mainland 99 % of the time at the Natural Earth 110m
    ///    simplification level.
    /// 2. Take that ring's lat/lon bounding rectangle.
    /// 3. Return the rectangle's geometric centre.
    ///
    /// Returns `nil` only for malformed input (no polygons, all
    /// rings empty) — never throws, never crashes.
    ///
    /// Known limitation — antimeridian-spanning largest ring
    /// -----------------------------------------------------
    ///
    /// A handful of countries (Russia, USA + Aleutians, Fiji, NZ
    /// across the Chatham islands) have a largest ring that
    /// crosses the 180°/-180° seam. Naïve bbox over their
    /// vertices spans nearly the full longitude range, so the
    /// returned "centre" lands somewhere in the Atlantic instead
    /// of central Russia / continental USA. We accept this
    /// because:
    ///
    /// - The CTA fires on **unvisited** countries; an off-target
    ///   prefill is mildly annoying, never blocking — the user
    ///   pans to the actual coffee spot anyway.
    /// - At Natural Earth 110m the only common case is Russia,
    ///   which is almost always *visited* once a user has any
    ///   non-trivial record set, so it never hits this CTA.
    /// - The fix (largest-gap longitude shift, mirrors C64
    ///   polish v2's `AntimeridianFit`) was rolled back from the
    ///   Countries-camera path because it broke other cases; the
    ///   same risk applies here. Not worth it for v1.
    public static func boundingBoxCenter(of geometry: CountryGeometry) -> Location.Coordinates? {
        guard let largestRing = geometry.polygons.max(by: { $0.count < $1.count }),
              !largestRing.isEmpty else {
            return nil
        }

        var minLat = Double.greatestFiniteMagnitude
        var maxLat = -Double.greatestFiniteMagnitude
        var minLon = Double.greatestFiniteMagnitude
        var maxLon = -Double.greatestFiniteMagnitude

        for c in largestRing {
            if c.latitude < minLat { minLat = c.latitude }
            if c.latitude > maxLat { maxLat = c.latitude }
            if c.longitude < minLon { minLon = c.longitude }
            if c.longitude > maxLon { maxLon = c.longitude }
        }

        return Location.Coordinates(
            latitude: (minLat + maxLat) / 2.0,
            longitude: (minLon + maxLon) / 2.0
        )
    }
}

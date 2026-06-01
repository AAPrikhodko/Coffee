import Foundation

/// Maps a MapKit POI category onto the bundled `CatalogPlaceType.id`
/// the AddRecord form should auto-select for that POI.
///
/// Used in two seams:
/// 1. **C96 auto-detect** — when AddRecord opens, the form pulls a
///    one-shot coordinate, reverse-geocodes it, then snaps to the
///    nearest POI inside `Self.snapRadiusMeters`. The snapped POI's
///    `category` decides whether the saved record reads as `"cafe"`
///    or the catch-all `"other"`.
/// 2. **C96 manual pick** — when the user opens the detail map and
///    taps a POI marker (or pans within snap distance of one),
///    `LocationDetailMapViewModel.select()` re-uses the same mapper
///    so the produced `Place` carries the inferred category instead
///    of defaulting to `"cafe"`.
///
/// Why a static mapper instead of inlining the switch
/// --------------------------------------------------
///
/// Bakery is a real MapKit category but our bundled `place_types.json`
/// has no `"bakery"` id — closest semantic neighbour is `"cafe"`. We
/// fold that decision into one place so adding a real `"bakery"` id in
/// the future is a one-line catalog change + one-line mapper change,
/// not a hunt across the codebase.
public enum AddRecordPOIPlaceTypeMapper {

    /// Distance from the pin within which a POI is considered "the
    /// place the user meant". Mirrors
    /// `LocationDetailMapViewModel.poiSnapRadiusMeters` so the
    /// auto-detect snap radius matches the manual-pick snap radius
    /// (otherwise the same coordinate could yield different
    /// `placeTypeID`s depending on whether the user opened the map
    /// or not — confusing).
    public static let snapRadiusMeters: Double = 30

    /// Bundled catalog id used when no POI matches. Mirrors
    /// `AddRecordSmartDefaults.defaultPlaceTypeID` — keeping both
    /// constants in sync is a one-search-and-replace if we ever
    /// rename the catch-all id.
    public static let fallbackPlaceTypeID: String = "other"

    /// Maps a snapped `Location.NearbyPOI.Category` onto a
    /// `CatalogPlaceType.id`.
    ///
    /// Bakery folds onto `"cafe"` because the bundled catalog has
    /// no separate bakery entry; both surface as a coffee-adjacent
    /// venue in the user's mental model. Anything else falls
    /// through to `"other"` — defensive, the live POI service only
    /// emits `cafe`/`bakery` today (filter set in
    /// `LiveNearbyPOIService.search`).
    public static func placeTypeID(for category: Location.NearbyPOI.Category) -> String {
        switch category {
        case .cafe, .bakery:
            return "cafe"
        case .other:
            return fallbackPlaceTypeID
        }
    }

    /// Returns the closest POI that sits within `snapRadiusMeters`
    /// of `pin`, or `nil` when the candidate list is empty / no POI
    /// is close enough. Pure helper extracted from the auto-detect
    /// pipeline so tests can pin the exact snap behaviour without
    /// mocking a full geocoder.
    public static func snappedPOI(
        from candidates: [Location.NearbyPOI],
        pin: Location.Coordinates
    ) -> Location.NearbyPOI? {
        guard !candidates.isEmpty else { return nil }
        return candidates
            .map { (poi: $0, distance: pin.distance(to: $0.coordinates)) }
            .filter { $0.distance <= snapRadiusMeters }
            .min(by: { $0.distance < $1.distance })?
            .poi
    }
}

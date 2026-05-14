import Foundation

/// Pre-positioning hint handed to `AddRecordViewModel` at construction
/// time so the embedded place-picker map opens at a useful starting
/// camera instead of the user's profile-country fallback.
///
/// Used by **GeoMap → AddRecord** entry points (C65c, Phase 6
/// wrap-up):
///
/// 1. **E3 long-press on empty Pins map** → "Add coffee here" with
///    the exact tapped coordinates.
/// 2. **Country detail sheet → "Add coffee in {Country}" CTA** on
///    an unvisited country (D-C62.7) → coordinates resolved to the
///    bbox-centre of the country's largest polygon ring (computed
///    in `GeoMapTabView` from the already-loaded `CountryGeometry`
///    snapshot — no separate centroid catalog).
///
/// The prefill is intentionally **non-mutating**: it only feeds
/// the AddRecord VM's `fallbackCoordinates` (which the detail map
/// uses as `initialCoordinates` and the search service uses as
/// `regionProvider` bias). It does not seed `draft.place` — the
/// user still picks their actual place via the existing map flow.
/// This matches the spec's expectation (`coffee.md` L164: "страна
/// по умолчанию будет отображаться выбранная" — i.e. *displayed*
/// by default, not *committed*).
///
/// Today the struct carries a single optional field; it stays a
/// named struct (rather than a bare `Location.Coordinates?`)
/// because:
///
/// - Future-proofing: Calendar / search / Home shortcuts may want
///   to add `placeTypeID`, `drinkTypeID`, `notes`, etc. without
///   reshaping every factory closure callsite.
/// - Self-documenting at the closure type: `(AddRecordPrefill?) ->
///   AddRecordViewModel` reads as intent ("prefill hints"), not
///   as plumbing ("a coordinate pair").
public struct AddRecordPrefill: Equatable, Sendable {

    /// Map-camera anchor for the embedded detail-map and the
    /// `LocationSearchViewModel` region bias. `nil` ⇒ the AddRecord
    /// VM falls back to its configured profile-country coordinates,
    /// the same behaviour as `presentAddRecord(prefill: nil)`.
    public let coordinates: Location.Coordinates?

    public init(coordinates: Location.Coordinates? = nil) {
        self.coordinates = coordinates
    }
}

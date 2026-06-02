import Foundation

/// Pre-positioning hint handed to `AddRecordViewModel` at construction
/// time so the embedded place-picker map opens at a useful starting
/// camera, the form's currency picker reflects the entry-point's
/// country, and the auto-detect pipeline doesn't clobber an
/// explicitly-chosen country.
///
/// Used by **GeoMap → AddRecord** entry points (C65c, Phase 6
/// wrap-up; expanded in C100a):
///
/// 1. **E3 long-press on empty Pins map** → "Add coffee here" with
///    the exact tapped coordinates. `countryCode` / `currencyCode`
///    are intentionally `nil` here — the long-press anchor
///    coordinates are authoritative; auto-detect still runs and
///    fills the place if the user lets it.
/// 2. **Country detail sheet → "Add coffee in {Country}" CTA** on
///    an unvisited country (D-C62.7) → coordinates resolved to the
///    bbox-centre of the country's largest polygon ring. **All
///    three** fields (`coordinates`, `countryCode`, `currencyCode`)
///    are non-`nil` here — the user has explicitly chosen the
///    country, so the form's currency picker should already read
///    EUR for "Add coffee in Italy", and auto-detect must NOT
///    quietly replace the place with the user's actual physical
///    location.
///
/// Behaviour split between fields
/// ------------------------------
///
/// - **`coordinates`** — feeds `AddRecordViewModel.fallbackCoordinates`,
///   which the embedded detail-map uses as its initial camera and
///   the search service uses as its `regionProvider` bias.
/// - **`currencyCode`** — overrides the profile-default currency
///   used by `AddRecordViewModel.seeded(...)` when `draft.currencyCode`
///   is empty. ISO-4217 alpha-3 code; the VM uppercases and
///   length-validates it like any other currency input. `nil` keeps
///   the existing fallback-to-profile behaviour.
/// - **`countryCode`** — currently a *signal* used solely by the VM
///   to suppress the C96 auto-detect pipeline (the user has named
///   a country, the device's GPS location is no longer the right
///   default). The country code is also forwarded into telemetry /
///   analytics paths if/when those land. ISO-3166-1 alpha-2.
///
/// The prefill is still **non-mutating with respect to `draft.place`**:
/// passing it does NOT seed `draft.place`. The user still picks
/// their actual place via the existing map flow. C100a-flavoured
/// rationale (`coffee.md` L164: "страна по умолчанию будет
/// отображаться выбранная" — *displayed*, not *committed*):
/// committing a country-centroid point as a real place would mean
/// the user could accidentally save a record at "the geographic
/// centre of Russia / Australia / France" — a useless data point.
/// Instead the country choice flows into the *currency* and the
/// map's *initial camera*, while the actual `Place` is still up
/// to the user.
public struct AddRecordPrefill: Equatable, Sendable {

    /// Map-camera anchor for the embedded detail-map and the
    /// `LocationSearchViewModel` region bias. `nil` ⇒ the AddRecord
    /// VM falls back to its configured profile-country coordinates,
    /// the same behaviour as `presentAddRecord(prefill: nil)`.
    public let coordinates: Location.Coordinates?

    /// ISO-3166-1 alpha-2 country code the user explicitly chose
    /// (Country detail sheet CTA). When non-`nil`, the AddRecord VM
    /// suppresses its auto-detect pipeline so the user's actual
    /// physical GPS location doesn't quietly replace the
    /// country-centroid camera anchor with whatever cafe they're
    /// currently sitting in. `nil` ⇒ no signal, auto-detect runs
    /// normally (long-press / floating Add flows).
    public let countryCode: String?

    /// ISO-4217 alpha-3 currency code derived from `countryCode` at
    /// the call site (`CurrencyCatalog.currency(forCountry:)`).
    /// Seeds `draft.currencyCode` when the form opens so the numpad
    /// / picker show the chosen country's currency without the user
    /// having to switch. `nil` ⇒ profile-default (existing behaviour).
    public let currencyCode: String?

    /// Optional starting `Place` for `draft.place` (C100a.1). Used by
    /// the Country-detail CTA flow to pre-fill the form with the
    /// country's *capital city* (resolved via
    /// `CountryCapitalCoords.capital(for:)` at the call site) so the
    /// embedded map preview opens with a meaningful address card
    /// ("Stockholm, Sweden") instead of an empty water tile.
    ///
    /// The user can pan the embedded map → push the detail picker →
    /// pick a different place; that overrides this seed exactly the
    /// same way it overrides any other initial place. Auto-detect
    /// (C96) is still skipped for this flow because `countryCode`
    /// is set — the seed is the user's last-line-of-defence default,
    /// not a temporary placeholder waiting to be replaced.
    public let place: Location.Place?

    public init(
        coordinates: Location.Coordinates? = nil,
        countryCode: String? = nil,
        currencyCode: String? = nil,
        place: Location.Place? = nil
    ) {
        self.coordinates = coordinates
        self.countryCode = countryCode
        self.currencyCode = currencyCode
        self.place = place
    }
}

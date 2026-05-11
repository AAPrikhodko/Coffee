import Foundation

/// Pre-resolved callout copy for one pin (C60).
///
/// Why a dedicated Presentation type
/// ---------------------------------
///
/// - `GeoMapPin` is Domain-pure: it can't reach `AppCatalogs` or
///   `customDrinkTypes` because that would drag the catalog layer
///   into Domain tests. So the bridge happens here, in
///   Presentation, where we have the catalog readily available.
/// - The map bridge (`LocationsMapView`) needs *strings*, not
///   `Record`s. Making the conversion eager (at sync time) means
///   the callout opens instantly on tap with no async catalog
///   lookup mid-frame — important on cold pin-taps where the
///   first frame's contention budget is tight.
///
/// What's deliberately not here
/// ----------------------------
///
/// - **No price text.** Price formatting needs an FX snapshot to
///   normalise across currencies; threading that into the GeoMap
///   VM doubles its dependency surface for one callout line. Price
///   shows up in the bottom sheet (`RecordDetailSheet`) where we
///   have the full `Record` + locale and don't have to compete
///   with MapKit's tight callout layout.
/// - **No relative-date text** ("Yesterday at 3:24 PM"). The
///   callout's subtitle is short — keeping it just the place line
///   keeps the callout lightweight and readable; the date sits
///   inside the bottom sheet where there's room to breathe.
public struct GeoMapPinDisplay: Equatable, Sendable {

    public let pin: GeoMapPin

    /// Top callout line. Drink-type display name resolved via the
    /// system catalog (or the user's custom drink), falling back
    /// to a localised "Coffee" placeholder when the id is unknown
    /// (deprecated / orphaned record).
    public let title: String

    /// Bottom callout line — usually `place.name · city`,
    /// gracefully degrades when either field is missing. `nil`
    /// when neither place name nor city is known (rare, but
    /// possible for hand-typed coordinates).
    public let subtitle: String?

    public init(pin: GeoMapPin, title: String, subtitle: String?) {
        self.pin = pin
        self.title = title
        self.subtitle = subtitle
    }
}

// MARK: - Builder

extension GeoMapPinDisplay {

    /// Builds the display projection from the pin's underlying
    /// `Record` plus the catalog state. Call from the VM where the
    /// records snapshot, custom drinks, and `AppCatalogs` are all
    /// in scope.
    ///
    /// The unknown-drink fallback uses a *localised* string (not
    /// just the raw drinkTypeID) — surfacing "esp_classic_v2" in
    /// a callout would look like a bug to the user. The
    /// `AppCatalogs.drinkType(id:)` returning `nil` path is real:
    /// records logged with a drink type that was later renamed in
    /// the catalog will hit it.
    public static func build(
        pin: GeoMapPin,
        record: Record?,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType]
    ) -> GeoMapPinDisplay {
        let title = drinkDisplayName(
            drinkTypeID: pin.drinkTypeID,
            catalogs: catalogs,
            customDrinkTypes: customDrinkTypes
        )
        let subtitle = subtitleLine(pin: pin, record: record)
        return GeoMapPinDisplay(pin: pin, title: title, subtitle: subtitle)
    }

    /// Resolve order: custom drink (uuid match) → system catalog →
    /// localised "Coffee" placeholder. Same precedence
    /// `ChartsRecordRow` uses, so the same record reads
    /// identically across surfaces.
    private static func drinkDisplayName(
        drinkTypeID: String,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType]
    ) -> String {
        if let custom = customDrinkTypes.first(where: { $0.id.uuidString == drinkTypeID }) {
            return custom.name
        }
        if let system = catalogs.drinkType(id: drinkTypeID) {
            return system.displayName
        }
        return String(localized: "geoMap.callout.unknownDrink")
    }

    /// `Place name · City`, dropping either side when missing.
    /// Falls back to country code when even city is unknown so
    /// the user sees *some* "where" hint. Returns `nil` when
    /// nothing is resolvable.
    private static func subtitleLine(pin: GeoMapPin, record: Record?) -> String? {
        var parts: [String] = []
        if let placeName = record?.place.displayTitle.trimmingCharacters(in: .whitespaces),
           !placeName.isEmpty {
            parts.append(placeName)
        }
        if let city = pin.cityName?.trimmingCharacters(in: .whitespaces),
           !city.isEmpty,
           // Avoid "Pushkin Café · Pushkin Café" when the place
           // name happens to equal the city.
           parts.contains(city) == false {
            parts.append(city)
        }
        if parts.isEmpty, let country = pin.countryCode, !country.isEmpty {
            parts.append(country)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

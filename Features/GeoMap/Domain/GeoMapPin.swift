import Foundation

/// Pure-core projection of a single record onto the Locations map (C59).
///
/// `LocationsMapView` (the `UIViewRepresentable<MKMapView>` bridge)
/// converts each `GeoMapPin` into an `MKAnnotation` with a
/// `clusteringIdentifier`, then `MKMarkerAnnotationView` does the
/// rest natively (cluster grouping, auto-zoom on tap, animated
/// "explosion" when zooming in).
///
/// We deliberately keep this struct **out** of MapKit-land — no
/// `MKAnnotation` conformance, no `CLLocationCoordinate2D` storage.
/// The bridge layer in C59 is responsible for the MapKit conformance;
/// keeping this Domain-pure means C57 tests can iterate, sort, group
/// pins without importing MapKit.
public struct GeoMapPin: Identifiable, Equatable, Hashable, Sendable {

    /// Mirrors the underlying `Record.id` 1:1. Stable across re-renders
    /// so SwiftUI / MapKit diffing sees "the same pin" when records
    /// reload from the live stream.
    public let id: UUID

    /// Drink-type id (E1 progressive enhancement): `LocationsMapView`
    /// uses this to colour the pin via `AppPalette.drinkColor(...)`
    /// when all records under the pin share a single type. When pins
    /// merge into a cluster spanning multiple types, the renderer
    /// falls back to the neutral brand colour.
    public let drinkTypeID: String

    /// WGS-84 coordinates lifted off `record.place.coordinates`.
    /// Pure `Location.Coordinates` — bridge converts to
    /// `CLLocationCoordinate2D` at annotation-build time.
    public let coordinates: Location.Coordinates

    /// City name for the callout sub-line (D34). May be `nil` for
    /// rural points / international waters.
    public let cityName: String?

    /// ISO alpha-2 country code (already uppercased upstream).
    /// Surfaces in the callout flag-emoji and as a fallback grouping
    /// key when several pins from the same country sit at the same
    /// approximate coordinates.
    public let countryCode: String?

    /// Wall-clock instant the coffee was consumed. Pin recency is a
    /// *future* visual hook (see `Edit Record (cross-tab)` debt for
    /// the broader edit-flow conversation); right now the field
    /// simply lets the callout show "May 8, 2026".
    public let date: Date

    /// `true` when the underlying record has at least one usable
    /// photo URL. E2 progressive enhancement: pins with photos pick
    /// up a small `camera.fill` badge in the bottom-right.
    public let hasPhoto: Bool

    public init(
        id: UUID,
        drinkTypeID: String,
        coordinates: Location.Coordinates,
        cityName: String?,
        countryCode: String?,
        date: Date,
        hasPhoto: Bool
    ) {
        self.id = id
        self.drinkTypeID = drinkTypeID
        self.coordinates = coordinates
        self.cityName = cityName
        self.countryCode = countryCode
        self.date = date
        self.hasPhoto = hasPhoto
    }
}

// MARK: - Builder

extension GeoMapPin {

    /// Lifts a `Record` into a pin. `nil` when the record has no
    /// coordinates (no point in showing it on a map). Centralising
    /// this in one place keeps the C58 view-model and the C57 tests
    /// using the exact same projection.
    public static func from(_ record: Record) -> GeoMapPin? {
        return GeoMapPin(
            id: record.id,
            drinkTypeID: record.drinkTypeID,
            coordinates: record.place.coordinates,
            cityName: record.place.cityName,
            countryCode: record.place.countryCode,
            date: record.date,
            hasPhoto: !record.photoURLs.isEmpty
        )
    }
}

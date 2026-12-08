import Foundation

extension Location {
    /// One coffee-adjacent point of interest discovered around the
    /// current map viewport. Drives the tap-to-select annotations
    /// in `LocationDetailMapView`.
    ///
    /// Modelled after `MKMapItem` but stripped down to what the
    /// view actually renders. We keep `category` so the marker
    /// glyph can lean on it (a bakery should look subtly different
    /// from a coffee shop) and `address` so the address card can
    /// snap straight from the POI without a reverse-geocode hop.
    public struct NearbyPOI: Identifiable, Equatable, Hashable, Sendable {
        public enum Category: String, Equatable, Hashable, Sendable {
            case cafe
            case bakery
            case other
        }

        public let id: UUID
        /// Display name — `"Starbucks Reserve"`, `"Coffee Bean"`,
        /// `"Le Pain Quotidien"`. Always non-empty (the live impl
        /// drops POIs without one).
        public let name: String
        public let category: Category
        public let coordinates: Coordinates
        /// Full formatted address. Always non-empty; drives the
        /// address card when the user taps the POI.
        public let address: String
        public let cityName: String?
        public let countryCode: String?
        /// `MKMapItem.identifier.rawValue` of the POI (C134).
        public let mapItemID: String?

        public init(
            id: UUID = UUID(),
            name: String,
            category: Category,
            coordinates: Coordinates,
            address: String,
            cityName: String? = nil,
            countryCode: String? = nil,
            mapItemID: String? = nil
        ) {
            self.id = id
            self.name = name
            self.category = category
            self.coordinates = coordinates
            self.address = address
            self.cityName = cityName
            self.countryCode = countryCode?.uppercased()
            self.mapItemID = mapItemID
        }
    }

    /// Errors thrown by `NearbyPOIService` implementations. Same
    /// vocabulary as `PlaceSearchError` for call-site
    /// uniformity — we never propagate these to a user-visible
    /// banner (the map silently retries on next pan), but they
    /// help diagnostics.
    public enum NearbyPOIError: Error, Equatable, Sendable {
        case networkUnavailable
        case rateLimited
        case unknown(message: String)
    }

    /// Bounding box for POI lookups — center + an isotropic span
    /// in metres. Mapped into `MKCoordinateRegion` by the live
    /// implementation; the abstraction keeps the protocol
    /// MapKit-free so tests don't need to import it.
    public struct BoundingBox: Equatable, Hashable, Sendable {
        public let center: Coordinates
        /// Half-side of the bounding box, in metres. The live
        /// service builds an `MKCoordinateRegion` with both
        /// `latitudinalMeters` and `longitudinalMeters` set to
        /// `2 * spanMeters` (so the full width is `2 * spanMeters`).
        /// We name it "span" not "radius" because it's a square,
        /// not a circle.
        public let spanMeters: Double

        public init(center: Coordinates, spanMeters: Double) {
            self.center = center
            self.spanMeters = max(spanMeters, 1)
        }
    }

    /// Looks up coffee-adjacent POIs around a given bounding box.
    ///
    /// In production we use `MKLocalPointsOfInterestRequest` with
    /// `.cafe` and `.bakery` filters. The result count is capped
    /// inside the implementation so the map doesn't drown in 200
    /// markers at metropolitan zooms.
    public protocol NearbyPOIService: Sendable {
        /// - Parameters:
        ///   - region: Bounding box to search. The live impl
        ///     translates this into an `MKCoordinateRegion`.
        ///   - locale: Locale for the formatted addresses.
        ///   - limit: Cap on the number of POIs returned. The
        ///     implementation may return fewer.
        /// - Throws: `Location.NearbyPOIError`.
        func search(
            in region: BoundingBox,
            locale: Locale,
            limit: Int
        ) async throws -> [NearbyPOI]
    }
}

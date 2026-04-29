import Foundation

extension Location {
    /// Resolved address fields from a reverse-geocoding lookup.
    /// All fields except `formattedAddress` are optional — geocoders
    /// return varying levels of detail depending on the location
    /// (urban vs. middle of an ocean) and the locale.
    public struct GeocodedAddress: Equatable, Hashable, Sendable {
        /// Single human-readable address line for display: `"221B Baker
        /// Street, London, United Kingdom"`. Always non-empty.
        public let formattedAddress: String
        /// Locality / city. `nil` for places without one (parks,
        /// open ocean, deserts).
        public let cityName: String?
        /// Sub-locality / neighbourhood / district — `"Тверской район"`,
        /// `"Mission District"`, `"Shibuya"`. Comes from
        /// `CLPlacemark.subLocality`. Drives the secondary line on
        /// the address card so the user knows which corner of a
        /// city they're looking at — unique to the C38 places-first
        /// design.
        public let district: String?
        /// ISO 3166-1 alpha-2 country code. `nil` for international
        /// waters or geocoder errors.
        public let countryCode: String?
        /// Localised country name. `nil` for the same reasons as
        /// `countryCode`.
        public let countryName: String?
        /// Business / point-of-interest name when the geocoded result
        /// references one. Filled in for results that come from
        /// MapKit's POI search rather than plain reverse geocoding.
        public let pointOfInterestName: String?

        public init(
            formattedAddress: String,
            cityName: String? = nil,
            district: String? = nil,
            countryCode: String? = nil,
            countryName: String? = nil,
            pointOfInterestName: String? = nil
        ) {
            self.formattedAddress = formattedAddress
            self.cityName = cityName
            self.district = district
            self.countryCode = countryCode?.uppercased()
            self.countryName = countryName
            self.pointOfInterestName = pointOfInterestName
        }
    }

    /// Errors thrown by `GeocodingService` implementations.
    public enum GeocodingError: Error, Equatable {
        /// Network unreachable / request timed out.
        case networkUnavailable
        /// Apple's geocoder is rate-limiting us. Caller should back off
        /// (Phase 0.4 throttling rules apply).
        case rateLimited
        /// Coordinate is valid but the geocoder has no address data for
        /// it (middle of an ocean, etc.).
        case noResults
        /// Anything else — wrapped underlying error description for
        /// debugging logs.
        case unknown(message: String)
    }

    /// Resolves coordinates to human-readable addresses.
    ///
    /// Phase 2 only needs reverse geocoding: when the user drops a pin
    /// in the AddRecord map (C27), we ask the geocoder for the address
    /// and country. Forward geocoding / search will be added in C27 on
    /// top of MapKit's `MKLocalSearchCompleter`, which is the right tool
    /// for an interactive picker UI.
    public protocol GeocodingService: Sendable {
        /// Resolves a single address for the given coordinate.
        /// - Parameters:
        ///   - coordinates: Location to resolve.
        ///   - locale: Locale that controls the language of returned
        ///     fields (`countryName`, formatted address). Defaults to
        ///     `.current` at the call site.
        /// - Throws: `Location.GeocodingError`.
        func reverseGeocode(
            coordinates: Coordinates,
            locale: Locale
        ) async throws -> GeocodedAddress
    }
}

import Foundation

extension Location {
    /// One row in the search results list.
    ///
    /// Mirrors what `MKLocalSearch` gives back: a primary line
    /// (POI / street name), a secondary line (full formatted
    /// address), coordinates, and as much country / city info as
    /// the geocoder bothered to fill in.
    ///
    /// `id` is generated client-side at construction; MapKit
    /// results have no stable identifier so we mint a UUID per
    /// row.
    public struct PlaceSearchResult: Identifiable, Equatable, Hashable, Sendable {
        public let id: UUID
        /// Title shown in the list — POI / business name when
        /// available, otherwise the street line.
        public let title: String
        /// Secondary line — full formatted address. Always
        /// non-empty.
        public let subtitle: String
        public let coordinates: Coordinates
        public let cityName: String?
        public let countryCode: String?
        public let countryName: String?
        /// `MKMapItem.identifier.rawValue` of the resolved item (C134).
        public let mapItemID: String?

        public init(
            id: UUID = UUID(),
            title: String,
            subtitle: String,
            coordinates: Coordinates,
            cityName: String? = nil,
            countryCode: String? = nil,
            countryName: String? = nil,
            mapItemID: String? = nil
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.coordinates = coordinates
            self.cityName = cityName
            self.countryCode = countryCode?.uppercased()
            self.countryName = countryName
            self.mapItemID = mapItemID
        }
    }

    /// Errors thrown by `PlaceSearchService` implementations.
    public enum PlaceSearchError: Error, Equatable, Sendable {
        case networkUnavailable
        case rateLimited
        /// Query is too short / empty — the protocol gates on
        /// this before hitting the network so the UI can
        /// short-circuit without a service call.
        case queryTooShort
        /// We have a suggestion but `resolve` couldn't pull
        /// coordinates for it. Rare — usually only happens if
        /// the underlying place was deleted between completer
        /// suggestion and resolve.
        case resolveFailed
        case unknown(message: String)
    }

    /// Two-step place search.
    ///
    /// Step 1 — `searchSuggestions`: cheap, debounced, region-
    /// biased autosuggest. Returns titles/subtitles only — no
    /// coordinates. Backed by `MKLocalSearchCompleter` in
    /// production. Suggestions are dirt cheap so we hit this
    /// every keystroke.
    ///
    /// Step 2 — `resolve`: when the user taps a suggestion, we
    /// pay one `MKLocalSearch.start()` hop to get the actual
    /// coordinates and full formatted address. Apple's recommended
    /// pattern — used by Maps, Yelp, Foursquare — saves the bulk
    /// of API quota by only resolving rows the user actually
    /// picks.
    public protocol PlaceSearchService: Sendable {
        /// Returns up to `limit` suggestions for `query`. Implementations
        /// gate on a minimum query length (typically 2 characters) and
        /// throw `.queryTooShort` for anything below.
        ///
        /// - Parameters:
        ///   - query: User's typed string. Whitespace-trimmed by the
        ///     implementation.
        ///   - region: Optional bias — when non-nil, the completer
        ///     prefers results near these coordinates.
        ///   - locale: Locale used for the suggestion strings.
        ///   - limit: Maximum number of rows to return.
        /// - Throws: `Location.PlaceSearchError`.
        func searchSuggestions(
            query: String,
            region: Coordinates?,
            locale: Locale,
            limit: Int
        ) async throws -> [PlaceSearchSuggestion]

        /// Resolves a previously-returned suggestion into a fully
        /// fleshed-out `PlaceSearchResult` with coordinates and
        /// formatted address. Called once per user-tapped row.
        ///
        /// - Parameters:
        ///   - suggestion: A suggestion that came from
        ///     `searchSuggestions`. Implementations rely on the
        ///     suggestion's `resolveToken` to know how to round-trip
        ///     back to MapKit (or wherever).
        ///   - locale: Locale used for the formatted address.
        /// - Throws: `Location.PlaceSearchError`.
        func resolve(
            suggestion: PlaceSearchSuggestion,
            locale: Locale
        ) async throws -> PlaceSearchResult
    }
}

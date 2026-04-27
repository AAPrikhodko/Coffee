import Foundation

extension Location {
    /// One row in the search results list.
    ///
    /// Mirrors what `MKLocalSearch` gives back for a natural-language
    /// query: a primary line (POI / street name), a secondary line
    /// (full formatted address), coordinates, and as much country /
    /// city info as the geocoder bothered to fill in.
    ///
    /// `id` is generated client-side at construction; MapKit results
    /// have no stable identifier so we mint a UUID per row.
    public struct PlaceSearchResult: Identifiable, Equatable, Hashable, Sendable {
        public let id: UUID
        /// Title shown in the list — POI / business name when
        /// available, otherwise the street line.
        public let title: String
        /// Secondary line — full formatted address. Always non-empty.
        public let subtitle: String
        public let coordinates: Coordinates
        public let cityName: String?
        public let countryCode: String?
        public let countryName: String?

        public init(
            id: UUID = UUID(),
            title: String,
            subtitle: String,
            coordinates: Coordinates,
            cityName: String? = nil,
            countryCode: String? = nil,
            countryName: String? = nil
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.coordinates = coordinates
            self.cityName = cityName
            self.countryCode = countryCode?.uppercased()
            self.countryName = countryName
        }
    }

    /// Errors thrown by `PlaceSearchService` implementations.
    public enum PlaceSearchError: Error, Equatable, Sendable {
        case networkUnavailable
        case rateLimited
        /// Query is too short / empty — the protocol gates on this
        /// before hitting the network so the UI can short-circuit
        /// without a service call.
        case queryTooShort
        case unknown(message: String)
    }

    /// Forward search for places by free-text query.
    ///
    /// Phase 2 uses a one-shot search (`MKLocalSearch`) rather than the
    /// completer-based incremental UX. Reasons:
    /// - Simpler state machine for the View Model (single async call).
    /// - Tests don't need to mock a delegate-driven completer.
    /// - The result list density (≤ 10 rows) is plenty for the
    ///   AddRecord drag-to-pin flow; users who want autocomplete will
    ///   get it in Phase 3 when we extend the Map tab.
    public protocol PlaceSearchService: Sendable {
        /// Returns up to `limit` matches for `query`. Implementations
        /// are expected to gate on a minimum query length (typically
        /// 2 characters) and throw `.queryTooShort` for anything below.
        ///
        /// - Parameters:
        ///   - query: User's typed string. Whitespace-trimmed by the
        ///     implementation.
        ///   - region: Optional bias — when non-nil, the geocoder
        ///     prefers results near these coordinates within ~50km.
        ///   - locale: Locale used for the result strings (formatted
        ///     address, country name).
        ///   - limit: Maximum number of rows to return. The implementation
        ///     may return fewer.
        /// - Throws: `Location.PlaceSearchError`.
        func search(
            query: String,
            region: Coordinates?,
            locale: Locale,
            limit: Int
        ) async throws -> [PlaceSearchResult]
    }
}

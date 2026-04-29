import Foundation

extension Location {
    /// In-memory `PlaceSearchService` for SwiftUI previews and
    /// unit tests.
    ///
    /// The mock matches the production two-step shape:
    /// 1. `searchSuggestions` runs the configurable lookup over
    ///    `fixtures` and returns title/subtitle pairs.
    /// 2. `resolve` finds the corresponding fixture by
    ///    `resolveToken` and returns a full `PlaceSearchResult`.
    ///
    /// Configuration knobs:
    /// - `lookup` — closure that produces suggestions for a
    ///   query. The default fixture filters a small built-in
    ///   catalogue by case-insensitive substring match.
    /// - `failure` — when non-nil, every call throws this error.
    /// - `delay` — synthetic latency so views can be screenshotted
    ///   in their loading state.
    public struct PlaceSearchServiceMock: PlaceSearchService {

        public typealias Lookup = @Sendable (_ query: String, _ region: Coordinates?, _ limit: Int) -> [PlaceSearchResult]

        public var lookup: Lookup
        public var failure: PlaceSearchError?
        public var delay: TimeInterval
        public let recorder: CallRecorder

        public init(
            lookup: @escaping Lookup = Self.defaultLookup,
            failure: PlaceSearchError? = nil,
            delay: TimeInterval = 0
        ) {
            self.lookup = lookup
            self.failure = failure
            self.delay = delay
            self.recorder = CallRecorder()
        }

        public func searchSuggestions(
            query: String,
            region: Coordinates?,
            locale: Locale,
            limit: Int
        ) async throws -> [PlaceSearchSuggestion] {
            recorder.recordSuggestions(query: query)
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            if let failure { throw failure }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { throw PlaceSearchError.queryTooShort }
            // The mock encodes the resolved fixture's stable id in
            // the `resolveToken` so `resolve` can hop back. In
            // production the live impl encodes a real
            // `MKLocalSearchCompletion`-derived value.
            return lookup(trimmed, region, limit).map { result in
                PlaceSearchSuggestion(
                    title: result.title,
                    subtitle: result.subtitle,
                    resolveToken: result.id.uuidString
                )
            }
        }

        public func resolve(
            suggestion: PlaceSearchSuggestion,
            locale: Locale
        ) async throws -> PlaceSearchResult {
            recorder.recordResolve(token: suggestion.resolveToken)
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            if let failure { throw failure }
            // Match by resolveToken first — preserves identity if
            // the test sequence builds a suggestion through
            // `searchSuggestions`. Fall back to title match for
            // tests that synthesise suggestions directly.
            if let match = Self.fixtures.first(where: { $0.id.uuidString == suggestion.resolveToken }) {
                return match
            }
            if let match = Self.fixtures.first(where: { $0.title == suggestion.title }) {
                return match
            }
            throw PlaceSearchError.resolveFailed
        }

        /// Default lookup used by previews. Filters a small
        /// in-memory catalogue of well-known coffee spots by
        /// case-insensitive substring match.
        public static let defaultLookup: Lookup = { query, _, limit in
            let needle = query.lowercased()
            return Array(
                Self.fixtures
                    .filter { $0.title.lowercased().contains(needle) || $0.subtitle.lowercased().contains(needle) }
                    .prefix(limit)
            )
        }

        public static let fixtures: [PlaceSearchResult] = [
            PlaceSearchResult(
                title: "Monmouth Coffee Company",
                subtitle: "27 Monmouth St, London WC2H 9EU, United Kingdom",
                coordinates: Coordinates(latitude: 51.5125, longitude: -0.1240),
                cityName: "London",
                countryCode: "GB",
                countryName: "United Kingdom"
            ),
            PlaceSearchResult(
                title: "Blue Bottle Coffee",
                subtitle: "66 Mint St, San Francisco, CA 94103, United States",
                coordinates: Coordinates(latitude: 37.7826, longitude: -122.4090),
                cityName: "San Francisco",
                countryCode: "US",
                countryName: "United States"
            ),
            PlaceSearchResult(
                title: "Double B",
                subtitle: "Тверская ул., 12с2, Москва, Россия",
                coordinates: Coordinates(latitude: 55.7634, longitude: 37.6053),
                cityName: "Москва",
                countryCode: "RU",
                countryName: "Россия"
            ),
            PlaceSearchResult(
                title: "% Arabica Kyoto",
                subtitle: "87-2 Hoshinocho, Higashiyama Ward, Kyoto, Japan",
                coordinates: Coordinates(latitude: 34.9978, longitude: 135.7831),
                cityName: "Kyoto",
                countryCode: "JP",
                countryName: "Japan"
            )
        ]

        public final class CallRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _suggestionQueries: [String] = []
            private var _resolveTokens: [String] = []

            public var suggestionQueries: [String] {
                lock.lock(); defer { lock.unlock() }
                return _suggestionQueries
            }

            public var resolveTokens: [String] {
                lock.lock(); defer { lock.unlock() }
                return _resolveTokens
            }

            func recordSuggestions(query: String) {
                lock.lock(); defer { lock.unlock() }
                _suggestionQueries.append(query)
            }

            func recordResolve(token: String) {
                lock.lock(); defer { lock.unlock() }
                _resolveTokens.append(token)
            }
        }
    }
}

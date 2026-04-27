import Foundation

extension Location {
    /// In-memory `PlaceSearchService` for SwiftUI previews and unit
    /// tests.
    ///
    /// Configuration knobs:
    /// - `lookup` — closure that produces results for a query. The
    ///   default fixture filters a small built-in catalogue by
    ///   case-insensitive substring match.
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

        public func search(
            query: String,
            region: Coordinates?,
            locale: Locale,
            limit: Int
        ) async throws -> [PlaceSearchResult] {
            recorder.record(query: query)
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            if let failure { throw failure }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { throw PlaceSearchError.queryTooShort }
            return lookup(trimmed, region, limit)
        }

        /// Default lookup used by previews. Filters a small in-memory
        /// catalogue of well-known coffee spots by case-insensitive
        /// substring match.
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
            private var _queries: [String] = []

            public var queries: [String] {
                lock.lock(); defer { lock.unlock() }
                return _queries
            }

            func record(query: String) {
                lock.lock(); defer { lock.unlock() }
                _queries.append(query)
            }
        }
    }
}

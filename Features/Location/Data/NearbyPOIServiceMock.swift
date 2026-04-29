import Foundation

extension Location {
    /// In-memory `NearbyPOIService` for SwiftUI previews and unit
    /// tests.
    ///
    /// Configuration knobs:
    /// - `lookup` — closure that produces POIs for a given
    ///   bounding box. The default fixture returns the 3
    ///   built-in entries that fall inside the box (or all of
    ///   them when the box is the global one).
    /// - `failure` — when non-nil, every call throws this error.
    /// - `delay` — synthetic latency to exercise loading states.
    public struct NearbyPOIServiceMock: NearbyPOIService {

        public typealias Lookup = @Sendable (_ region: BoundingBox, _ limit: Int) -> [NearbyPOI]

        public var lookup: Lookup
        public var failure: NearbyPOIError?
        public var delay: TimeInterval
        public let recorder: CallRecorder

        public init(
            lookup: @escaping Lookup = Self.defaultLookup,
            failure: NearbyPOIError? = nil,
            delay: TimeInterval = 0
        ) {
            self.lookup = lookup
            self.failure = failure
            self.delay = delay
            self.recorder = CallRecorder()
        }

        public func search(
            in region: BoundingBox,
            locale: Locale,
            limit: Int
        ) async throws -> [NearbyPOI] {
            recorder.record(region: region, limit: limit)
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            if let failure { throw failure }
            return lookup(region, limit)
        }

        /// Default lookup: returns fixtures that fall within the
        /// bounding box (great-circle distance from `region.center`
        /// less than `region.spanMeters * sqrt(2)` — the diagonal
        /// of the square box). Falls back to all fixtures when
        /// the box is huge so previews always render something.
        public static let defaultLookup: Lookup = { region, limit in
            let radius = region.spanMeters * 1.414 // sqrt(2) approx
            let inside = Self.fixtures.filter { poi in
                region.center.distance(to: poi.coordinates) <= radius
            }
            let pool = inside.isEmpty && region.spanMeters > 100_000 ? Self.fixtures : inside
            return Array(pool.prefix(limit))
        }

        /// Curated fixtures — five well-known coffee spots
        /// distributed across continents so previews look real
        /// regardless of the configured map centre.
        public static let fixtures: [NearbyPOI] = [
            NearbyPOI(
                name: "Monmouth Coffee Company",
                category: .cafe,
                coordinates: Coordinates(latitude: 51.5125, longitude: -0.1240),
                address: "27 Monmouth St, London WC2H 9EU, United Kingdom",
                cityName: "London",
                countryCode: "GB"
            ),
            NearbyPOI(
                name: "Blue Bottle Coffee",
                category: .cafe,
                coordinates: Coordinates(latitude: 37.7826, longitude: -122.4090),
                address: "66 Mint St, San Francisco, CA 94103, United States",
                cityName: "San Francisco",
                countryCode: "US"
            ),
            NearbyPOI(
                name: "Double B",
                category: .cafe,
                coordinates: Coordinates(latitude: 55.7634, longitude: 37.6053),
                address: "Тверская ул., 12с2, Москва, Россия",
                cityName: "Москва",
                countryCode: "RU"
            ),
            NearbyPOI(
                name: "Le Pain Quotidien",
                category: .bakery,
                coordinates: Coordinates(latitude: 48.8566, longitude: 2.3522),
                address: "8 Rue de la Paix, 75002 Paris, France",
                cityName: "Paris",
                countryCode: "FR"
            ),
            NearbyPOI(
                name: "% Arabica Kyoto",
                category: .cafe,
                coordinates: Coordinates(latitude: 34.9978, longitude: 135.7831),
                address: "87-2 Hoshinocho, Higashiyama Ward, Kyoto, Japan",
                cityName: "Kyoto",
                countryCode: "JP"
            )
        ]

        public final class CallRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _calls: [(region: BoundingBox, limit: Int)] = []

            public var calls: [(region: BoundingBox, limit: Int)] {
                lock.lock(); defer { lock.unlock() }
                return _calls
            }

            func record(region: BoundingBox, limit: Int) {
                lock.lock(); defer { lock.unlock() }
                _calls.append((region, limit))
            }
        }
    }
}

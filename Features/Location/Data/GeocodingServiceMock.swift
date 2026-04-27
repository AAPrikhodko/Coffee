import Foundation

extension Location {
    /// In-memory `GeocodingService` for SwiftUI previews and unit tests.
    ///
    /// Two configuration knobs:
    /// - `lookup` — a function that returns the canned address for a
    ///   coordinate. Defaults to a fixture suitable for previews.
    /// - `failure` — when non-nil, every call throws this error
    ///   instead of returning a result. Lets tests exercise error paths.
    public struct GeocodingServiceMock: GeocodingService {

        public typealias Lookup = @Sendable (Coordinates) -> GeocodedAddress

        public var lookup: Lookup
        public var failure: GeocodingError?
        /// Recorded coordinates from each `reverseGeocode` call. Tests
        /// inspect this to verify the right point was geocoded. Wrapped
        /// in a class so the struct stays cheap to copy.
        public let recorder: CallRecorder

        public init(
            lookup: @escaping Lookup = { _ in .fixture },
            failure: GeocodingError? = nil
        ) {
            self.lookup = lookup
            self.failure = failure
            self.recorder = CallRecorder()
        }

        public func reverseGeocode(
            coordinates: Coordinates,
            locale: Locale
        ) async throws -> GeocodedAddress {
            recorder.record(coordinates)
            if let failure { throw failure }
            return lookup(coordinates)
        }

        public final class CallRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _calls: [Coordinates] = []

            public var calls: [Coordinates] {
                lock.lock(); defer { lock.unlock() }
                return _calls
            }

            func record(_ coordinate: Coordinates) {
                lock.lock(); defer { lock.unlock() }
                _calls.append(coordinate)
            }
        }
    }
}

extension Location.GeocodedAddress {
    /// Default fixture used by previews — a recognisable London address.
    public static let fixture: Location.GeocodedAddress = Location.GeocodedAddress(
        formattedAddress: "221B Baker Street, London, United Kingdom",
        cityName: "London",
        countryCode: "GB",
        countryName: "United Kingdom",
        pointOfInterestName: nil
    )
}

extension Location.Place {
    /// Default fixture used by previews — points at the London cafe
    /// scene so screenshots look real without any geocoder calls.
    public static let fixture: Location.Place = Location.Place(
        name: "Monmouth Coffee Company",
        coordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.1240),
        address: "27 Monmouth St, London WC2H 9EU, United Kingdom",
        cityName: "London",
        countryCode: "GB",
        placeTypeID: "cafe"
    )
}

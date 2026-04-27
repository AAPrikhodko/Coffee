import Foundation
import CoreLocation

extension Location {
    /// Pair of WGS-84 latitude/longitude in decimal degrees.
    ///
    /// Validation: latitude must be in `[-90, 90]`, longitude in
    /// `[-180, 180]`. Constructors clamp out-of-range inputs rather
    /// than crashing — coordinates from MapKit drag gestures and
    /// user input are not always perfectly bounded.
    public struct Coordinates: Equatable, Hashable, Sendable, Codable {
        public let latitude: Double
        public let longitude: Double

        public init(latitude: Double, longitude: Double) {
            self.latitude = Self.clampLatitude(latitude)
            self.longitude = Self.normalizeLongitude(longitude)
        }

        public init(_ coordinate: CLLocationCoordinate2D) {
            self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
        }

        public init(_ location: CLLocation) {
            self.init(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        }

        // MARK: - Conversions

        public var clCoordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }

        public var clLocation: CLLocation {
            CLLocation(latitude: latitude, longitude: longitude)
        }

        /// Approximate great-circle distance to another coordinate, in
        /// metres. Routes through `CLLocation.distance(from:)` so the
        /// computation matches whatever Apple ships.
        public func distance(to other: Coordinates) -> CLLocationDistance {
            clLocation.distance(from: other.clLocation)
        }

        // MARK: - Validation helpers

        private static func clampLatitude(_ value: Double) -> Double {
            min(max(value, -90), 90)
        }

        /// Wraps longitude into `[-180, 180]`. Allows callers (e.g. map
        /// drag gestures around the antimeridian) to pass values like
        /// `185°` and have them map back to the equivalent `-175°`.
        private static func normalizeLongitude(_ value: Double) -> Double {
            var v = value
            while v > 180 { v -= 360 }
            while v < -180 { v += 360 }
            return v
        }
    }
}

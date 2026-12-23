import Foundation

/// What the map card shows: the visited countries and cities, most cups
/// first. Same numbers as the map tab.
public struct ShareMapCard: Equatable, Sendable {

    public struct Country: Equatable, Sendable, Identifiable {
        public var code: String
        public var name: String
        public var flag: String
        public var id: String { code }
    }

    public struct City: Equatable, Sendable {
        public var name: String
        public var coordinates: Location.Coordinates
    }

    public enum Projection: String, CaseIterable, Sendable { case globe, world }
    public enum Labels: String, CaseIterable, Sendable { case countries, cities, none }

    public struct Options: Equatable, Sendable {
        public var projection: Projection
        public var labels: Labels
        public var flags = true
        public var numbers = true
        public var name = false
    }

    /// Names on the map stay readable up to here.
    public static let maxLabels = 6
    /// Beyond this angle from the centre a country slides to the edge of
    /// the globe or behind it.
    static let globeReachDegrees = 42.0

    public var countries: [Country]
    public var cities: [City]
    public var cityCount: Int
    public var cupCount: Int

    public static func make(
        aggregates: [String: GeoMapCountryAggregate],
        cities: [GeoMapCity],
        stats: GeoMapStats,
        locale: Locale = .current
    ) -> ShareMapCard {
        ShareMapCard(
            countries: aggregates.values
                .sorted { ($1.cupsCount, $0.countryCode) < ($0.cupsCount, $1.countryCode) }
                .map {
                    Country(
                        code: $0.countryCode,
                        name: locale.localizedString(forRegionCode: $0.countryCode) ?? $0.countryCode,
                        flag: CountryCatalog.flagEmoji(for: $0.countryCode)
                    )
                },
            cities: cities.map { City(name: $0.name, coordinates: $0.coordinates) },
            cityCount: stats.uniqueCities,
            cupCount: stats.totalCups
        )
    }

    /// Everything the map has to fit.
    public func visitedPoints(centers: [String: Location.Coordinates]) -> [Location.Coordinates] {
        cities.map(\.coordinates) + countries.compactMap { centers[$0.code] }
    }

    /// Neighbouring countries read best on a globe turned to them,
    /// countries on several continents on a flat map. City names only
    /// when there are few enough.
    public func suggestedOptions(centers: [String: Location.Coordinates]) -> Options {
        let cap = GlobeCap.enclosing(visitedPoints(centers: centers))
        let isWide = cap.radiusDegrees > Self.globeReachDegrees
        return Options(
            projection: isWide ? .world : .globe,
            labels: !isWide && cities.count <= Self.maxLabels ? .cities : .none
        )
    }
}

/// The smallest round piece of the globe around a set of points
/// (Bădoiu–Clarkson: step towards the farthest point, ever shorter).
public struct GlobeCap: Equatable, Sendable {
    public var center: Location.Coordinates
    public var radiusDegrees: Double

    public static func enclosing(_ points: [Location.Coordinates]) -> GlobeCap {
        let vectors = points.map(UnitVector.init)
        guard var center = vectors.first else {
            return GlobeCap(center: .init(latitude: 25, longitude: 15), radiusDegrees: 90)
        }
        for step in 1...200 {
            guard let far = vectors.min(by: { $0.dot(center) < $1.dot(center) }) else { break }
            center = center.moved(towards: far, by: 1 / Double(step + 1))
        }
        let radius = vectors.map { acos(min(1, max(-1, $0.dot(center)))) }.max() ?? 0
        return GlobeCap(center: center.coordinates, radiusDegrees: radius * 180 / .pi)
    }
}

public struct UnitVector: Equatable, Sendable {
    public var x, y, z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public init(_ point: Location.Coordinates) {
        let latitude = point.latitude * .pi / 180, longitude = point.longitude * .pi / 180
        self.init(x: cos(latitude) * cos(longitude), y: cos(latitude) * sin(longitude), z: sin(latitude))
    }

    public func dot(_ other: UnitVector) -> Double { x * other.x + y * other.y + z * other.z }

    var coordinates: Location.Coordinates {
        .init(latitude: asin(min(1, max(-1, z))) * 180 / .pi, longitude: atan2(y, x) * 180 / .pi)
    }

    func moved(towards other: UnitVector, by share: Double) -> UnitVector {
        let v = UnitVector(
            x: x + (other.x - x) * share, y: y + (other.y - y) * share, z: z + (other.z - z) * share
        )
        let length = v.dot(v).squareRoot()
        // Exactly opposite points cancel out: stay where we are.
        guard length > 1e-9 else { return self }
        return UnitVector(x: v.x / length, y: v.y / length, z: v.z / length)
    }
}

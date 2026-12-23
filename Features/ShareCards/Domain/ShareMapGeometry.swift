import CoreGraphics
import Foundation

/// Country shapes prepared for drawing: thinned out, turned into unit
/// vectors (so a globe turning under a finger costs a few
/// multiplications per point), largest first, so that a country lying
/// inside another one is not painted over.
public struct ShareMapGeometry: Sendable {

    struct Ring: Sendable {
        var code: String
        var points: [Location.Coordinates]
        var vectors: [UnitVector]
    }

    let rings: [Ring]
    public let centers: [String: Location.Coordinates]
    /// West, east, south and north end of each country's main land.
    let edges: [String: [Location.Coordinates]]

    /// Finer than a pixel of the exported card at its closest zoom.
    private static let minStepDegrees = 0.04

    public init(countries: [CountryGeometry]) {
        var rings: [(area: Double, ring: Ring)] = []
        for country in countries {
            for polygon in country.polygons {
                var kept: [Location.Coordinates] = []
                for point in polygon {
                    if let last = kept.last,
                       abs(last.latitude - point.latitude) < Self.minStepDegrees,
                       abs(last.longitude - point.longitude) < Self.minStepDegrees { continue }
                    kept.append(point)
                }
                guard kept.count > 2 else { continue }
                let latitudes = kept.map(\.latitude), longitudes = kept.map(\.longitude)
                let area = (latitudes.max()! - latitudes.min()!) * (longitudes.max()! - longitudes.min()!)
                rings.append((area, Ring(code: country.id, points: kept, vectors: kept.map(UnitVector.init))))
            }
        }
        self.rings = rings.sorted { $0.area > $1.area }.map(\.ring)
        self.centers = Dictionary(
            countries.compactMap { country in
                CountryCentroid.boundingBoxCenter(of: country).map { (country.id, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        self.edges = Dictionary(
            countries.compactMap { country in
                guard let main = country.polygons.max(by: { $0.count < $1.count }),
                      let west = main.min(by: { $0.longitude < $1.longitude }),
                      let east = main.max(by: { $0.longitude < $1.longitude }),
                      let south = main.min(by: { $0.latitude < $1.latitude }),
                      let north = main.max(by: { $0.latitude < $1.latitude }) else { return nil }
                return (country.id, [west, east, south, north])
            },
            uniquingKeysWith: { first, _ in first }
        )
    }
}

/// Coordinates → card points.
public protocol ShareMapProjecting: Sendable {
    func point(_ coordinates: Location.Coordinates) -> CGPoint?
}

public struct GlobeProjection: ShareMapProjecting, Equatable {
    public var center: Location.Coordinates
    public var radius: CGFloat
    public var middle: CGPoint

    private let toViewer, east, north: UnitVector

    public init(center: Location.Coordinates, radius: CGFloat, middle: CGPoint) {
        self.center = center
        self.radius = radius
        self.middle = middle
        let latitude = center.latitude * .pi / 180, longitude = center.longitude * .pi / 180
        toViewer = UnitVector(center)
        east = UnitVector(x: -sin(longitude), y: cos(longitude), z: 0)
        north = UnitVector(x: -sin(latitude) * cos(longitude), y: -sin(latitude) * sin(longitude), z: cos(latitude))
    }

    /// The globe turned to `cap` and close enough for it to fill
    /// `halfWidth` on each side.
    public static func fitting(_ cap: GlobeCap, halfWidth: CGFloat, middle: CGPoint) -> GlobeProjection {
        let angle = min(80, max(5, cap.radiusDegrees * 1.08)) * .pi / 180
        return GlobeProjection(
            center: cap.center,
            radius: min(1500, max(215, halfWidth / sin(angle))),
            middle: middle
        )
    }

    public func point(_ coordinates: Location.Coordinates) -> CGPoint? {
        let v = UnitVector(coordinates)
        // The very edge is too flat for a dot or a name.
        guard v.dot(toViewer) > 0.12 else { return nil }
        return place(v.dot(east), v.dot(north))
    }

    /// Outline of a ring; the part behind the globe is laid along its
    /// edge. `nil` when nothing of it is in front.
    func outline(_ vectors: [UnitVector]) -> [CGPoint]? {
        var anyVisible = false
        let points = vectors.map { v -> CGPoint in
            var x = v.dot(east), y = v.dot(north)
            if v.dot(toViewer) >= 0 {
                anyVisible = true
            } else {
                let length = (x * x + y * y).squareRoot()
                if length > 0 { x /= length; y /= length }
            }
            return place(x, y)
        }
        return anyVisible ? points : nil
    }

    private func place(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: middle.x + radius * x, y: middle.y - radius * y)
    }

    /// The globe after a finger moved across it.
    public func turned(by translation: CGSize) -> GlobeProjection {
        let degrees = 180 / .pi / Double(radius)
        var longitude = center.longitude - Double(translation.width) * degrees / max(0.35, cos(center.latitude * .pi / 180))
        longitude = (longitude + 540).truncatingRemainder(dividingBy: 360) - 180
        let latitude = min(75, max(-75, center.latitude + Double(translation.height) * degrees))
        return GlobeProjection(
            center: .init(latitude: latitude, longitude: longitude), radius: radius, middle: middle
        )
    }
}

public struct WorldProjection: ShareMapProjecting, Equatable {
    public var west: Double
    public var east: Double
    public var width: CGFloat
    public var middleY: CGFloat

    /// Empty Pacific is cut off unless someone drank coffee there.
    public init(points: [Location.Coordinates], width: CGFloat, middleY: CGFloat) {
        let longitudes = points.map(\.longitude)
        west = longitudes.contains { $0 < -125 } ? -180 : -128
        east = longitudes.contains { $0 > 153 } ? 180 : 156
        self.width = width
        self.middleY = middleY
    }

    private var scale: CGFloat { width / (east - west) }

    public func point(_ coordinates: Location.Coordinates) -> CGPoint? { place(coordinates) }

    func place(_ coordinates: Location.Coordinates) -> CGPoint {
        CGPoint(
            x: (coordinates.longitude - west) * scale,
            // Stretched a little towards the familiar look; 14° is the
            // middle between Cape Horn and the north of Greenland.
            y: middleY - (coordinates.latitude - 14) * scale * 1.22
        )
    }
}

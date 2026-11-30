import Foundation
import MapKit

/// Pure geometry behind the "My country" map (C117): circle sizes,
/// the camera's opening rect and how far it may wander.
public enum MyCountryMapLayout {

    public static let minBubbleDiameter: Double = 30
    public static let maxBubbleDiameter: Double = 72

    /// How much further than the opening view the user may zoom out.
    public static let maxZoomOutFactor: Double = 1.8

    /// Smallest opening view, so a single city doesn't open at street level.
    static let minFocusSpanMeters: Double = 80_000

    /// Fallback view around the capital when the country has no polygon
    /// at Natural Earth 110m (Singapore, Malta, Monaco, …) and no cities.
    static let fallbackSpanMeters: Double = 300_000

    /// Circle diameter in points. Area grows with cups (√ scale), so ten
    /// cups don't look ten times wider than one.
    public static func bubbleDiameter(cups: Int) -> Double {
        let extra = (Double(max(cups, 1) - 1)).squareRoot() * 7
        return min(minBubbleDiameter + extra, maxBubbleDiameter)
    }

    /// City a cluster is named after: most cups, ties alphabetical.
    public static func leadingCity(_ cities: [GeoMapCity]) -> GeoMapCity? {
        cities.min { lhs, rhs in
            if lhs.cupsCount != rhs.cupsCount { return lhs.cupsCount > rhs.cupsCount }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// The rect the camera opens on: the country's mainland (largest
    /// ring) plus every city.
    ///
    /// Overseas rings are left out so France opens on France, not on the
    /// Atlantic; a city there still pulls the rect over. When the union
    /// would cover more than half the world (cities across the
    /// antimeridian from the mainland), the cities alone win.
    public static func focusRect(
        countryRings: [[Location.Coordinates]],
        cities: [Location.Coordinates],
        fallbackCenter: Location.Coordinates?
    ) -> MKMapRect? {
        let mainland = countryRings.max { $0.count < $1.count } ?? []
        let halfWorld = MKMapSize.world.width / 2

        var rect = AntimeridianFit.boundingRect(for: mainland + cities)
        if let candidate = rect, candidate.width > halfWorld {
            rect = AntimeridianFit.boundingRect(for: cities) ?? AntimeridianFit.boundingRect(for: mainland)
        }
        if let rect {
            return ensuringMinimumSpan(rect, meters: minFocusSpanMeters)
        }
        guard let fallbackCenter else { return nil }
        let point = MKMapPoint(fallbackCenter.clCoordinate)
        return ensuringMinimumSpan(
            MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0)),
            meters: fallbackSpanMeters
        )
    }

    /// Where the camera centre may go: the opening rect plus half of
    /// itself on every side, enough to pan around a border city.
    public static func boundaryRect(around focus: MKMapRect) -> MKMapRect {
        focus.insetBy(dx: -focus.width * 0.5, dy: -focus.height * 0.5)
    }

    private static func ensuringMinimumSpan(_ rect: MKMapRect, meters: Double) -> MKMapRect {
        let center = MKMapPoint(x: rect.midX, y: rect.midY)
        let minSide = meters * MKMapPointsPerMeterAtLatitude(center.coordinate.latitude)
        let dx = max(0, (minSide - rect.width) / 2)
        let dy = max(0, (minSide - rect.height) / 2)
        return rect.insetBy(dx: -dx, dy: -dy)
    }
}

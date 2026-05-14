import Foundation
import MapKit

/// Pure-core "smallest enclosing `MKMapRect`" function that
/// **correctly handles polygons crossing the antimeridian**
/// (Russia, Fiji, Kiribati, Tuvalu, US Alaska + mainland).
///
/// Why a separate type from the camera-fit call site
/// -------------------------------------------------
///
/// `CountriesMapView.applyInitialCamera()` previously inlined the
/// fit calculation as `coordinates.reduce(MKMapRect.null) { ... }`,
/// which **silently mishandled** Russia: vertices in raw lat/lon
/// span [-180°, +180°] (with Chukotka's Diomede islands wrapping
/// just past the dateline), and the naïve `MKMapRect.union` over
/// `MKMapPoint(coordinate:)` produces a rect whose horizontal
/// extent is "the entire world minus a tiny sliver". The camera
/// fits that and the user sees Western Europe with most of
/// Russia clipped or mis-centred.
///
/// The fix is the **largest-gap algorithm** (Apple's MapKit
/// internals use the same idea for global-region clamping):
///
/// 1. Sort all longitudes ascending in `[-180°, +180°]`.
/// 2. Compute the gaps between consecutive longitudes plus one
///    "wrap-gap" from the last back to the first across the
///    antimeridian.
/// 3. The largest gap is the **empty arc** that contains no
///    points. The bounding arc is its complement — that's the
///    minimal arc covering all longitudes.
/// 4. If the largest gap is the wrap-gap, the bounding arc is the
///    plain `[firstLon, lastLon]` range — no antimeridian
///    crossing, build the rect normally.
/// 5. Otherwise the bounding arc starts **after** the gap (at
///    `sortedLons[gapIdx + 1]`) and ends **before** the gap (at
///    `sortedLons[gapIdx]`), going east through the antimeridian.
///    The resulting `MKMapRect` has `origin.x` near the right
///    edge and `width = (worldWidth - originX) + endX` —
///    MapKit-native antimeridian-wrapping rect.
///
/// Latitude has no wrap concerns at the realistic range we care
/// about (no country's polygon straddles the pole), so we just
/// take `min/max` of latitudes for the vertical extent.
///
/// Lifting it out of `CountriesMapView` also makes the algorithm
/// **directly testable** without a SwiftUI host — see
/// `AntimeridianFitTests` for the Russia / USA-Alaska / Vatican /
/// single-point / empty cases.
public enum AntimeridianFit {

    /// Returns the smallest `MKMapRect` containing all
    /// `coordinates`, or `nil` for an empty input.
    ///
    /// - Important: For polygons that cross the antimeridian the
    ///   returned rect has `origin.x + size.width > MKMapSize.world.width`.
    ///   `MapCameraPosition.rect(_:)` and `MKMapView.setVisibleMapRect`
    ///   handle this representation natively (it's how MapKit
    ///   itself encodes wrapping rects), so callers don't need to
    ///   special-case it.
    public static func boundingRect(
        for coordinates: [Location.Coordinates]
    ) -> MKMapRect? {
        guard !coordinates.isEmpty else { return nil }

        // Latitude bounds.
        var minLat = coordinates[0].latitude
        var maxLat = coordinates[0].latitude
        for coord in coordinates.dropFirst() {
            minLat = Swift.min(minLat, coord.latitude)
            maxLat = Swift.max(maxLat, coord.latitude)
        }

        // Longitude bounds via "largest gap" algorithm.
        let sortedLons = coordinates.map(\.longitude).sorted()

        var maxGap: Double = 0
        var maxGapIndex: Int = 0
        if sortedLons.count >= 2 {
            for index in 0..<(sortedLons.count - 1) {
                let gap = sortedLons[index + 1] - sortedLons[index]
                if gap > maxGap {
                    maxGap = gap
                    maxGapIndex = index
                }
            }
        }

        // Wrap-gap: from the rightmost longitude across the
        // antimeridian back to the leftmost. For a single
        // longitude this is 360° (the entire circle is empty
        // except one point).
        let firstLon = sortedLons.first!
        let lastLon = sortedLons.last!
        let wrapGap = 360.0 - (lastLon - firstLon)

        // If the largest gap is the wrap-gap, the bounding arc
        // is the contiguous span [first, last] with no antimeridian
        // crossing. Otherwise the bounding arc wraps — start
        // *after* the gap, end *before* it, going east.
        let useWrap = maxGap > wrapGap

        let startLon: Double
        let endLon: Double
        if useWrap {
            startLon = sortedLons[maxGapIndex + 1]
            endLon = sortedLons[maxGapIndex]
        } else {
            startLon = firstLon
            endLon = lastLon
        }

        // Convert to projected MapKit space. The Y axis is taken
        // at lat=0 for both end-of-X reference points so the X
        // span isn't biased by latitude (Mercator's longitudinal
        // distance is constant across latitudes — the projection
        // stretches the Y axis instead).
        let startMP = MKMapPoint(
            CLLocationCoordinate2D(latitude: 0, longitude: startLon)
        )
        let endMP = MKMapPoint(
            CLLocationCoordinate2D(latitude: 0, longitude: endLon)
        )

        // Y bounds: highest latitude → lowest Y in Mercator
        // (north is up, but MapKit's Y grows southward).
        let topY = MKMapPoint(
            CLLocationCoordinate2D(latitude: maxLat, longitude: startLon)
        ).y
        let bottomY = MKMapPoint(
            CLLocationCoordinate2D(latitude: minLat, longitude: startLon)
        ).y

        let originX = startMP.x
        let originY = topY
        let height = bottomY - topY

        let width: Double
        if useWrap {
            // East-wrapping rect: from startMP.x (right side of
            // the world) → past the antimeridian → endMP.x (left
            // side of the world).
            let worldWidth = MKMapSize.world.width
            width = (worldWidth - startMP.x) + endMP.x
        } else {
            width = endMP.x - startMP.x
        }

        return MKMapRect(
            origin: MKMapPoint(x: originX, y: originY),
            size: MKMapSize(width: width, height: height)
        )
    }
}

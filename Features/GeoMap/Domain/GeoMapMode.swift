import Foundation

/// One of the two map presentations available on the GeoMap tab.
///
/// `locations` shows individual coffee pins with native
/// `MKClusterAnnotation` clustering (`LocationsMapView`, C59).
/// `countries` paints a heatmap-style overlay over country polygons
/// from Natural Earth (`CountriesMapView`, C61).
///
/// The two modes are intentionally separate views with their own
/// MapKit context: Locations needs a `UIViewRepresentable<MKMapView>`
/// for proper cluster animations, Countries uses iOS 17 SwiftUI
/// `Map { MapPolygon(...) }`. Sharing a single `Map` underneath would
/// cost cluster fidelity *and* fight the polygon overlay layer.
public enum GeoMapMode: String, CaseIterable, Identifiable, Sendable, Hashable {
    case locations
    case countries

    public var id: String { rawValue }

    /// SF Symbol used by the floating mode pill (D29). Picked to mirror
    /// the legacy iconography users may remember:
    /// - `mappin.and.ellipse` for the pin-and-cluster Locations mode,
    /// - `globe.europe.africa.fill` for the world-painted Countries mode.
    public var symbolName: String {
        switch self {
        case .locations: return "mappin.and.ellipse"
        case .countries: return "globe.europe.africa.fill"
        }
    }

    /// String-catalog key for the mode label. The pill renders this
    /// next to `symbolName`.
    public var localizationKey: String {
        switch self {
        case .locations: return "geoMap.mode.locations"
        case .countries: return "geoMap.mode.countries"
        }
    }
}

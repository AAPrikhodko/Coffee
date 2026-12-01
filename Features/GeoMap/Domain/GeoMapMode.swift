import Foundation

/// One of the map presentations available on the GeoMap tab.
///
/// `locations` shows individual coffee pins with native
/// `MKClusterAnnotation` clustering (`LocationsMapView`, C59).
/// `myCountry` (C117) highlights the home country and draws one
/// circle per city (`MyCountryMapView`). Hidden since C120: the circles
/// read too close to the pins; the code stays for a future
/// country drill-down.
/// `countries` paints a heatmap-style overlay over country polygons
/// from Natural Earth (`CountriesMapView`, C61).
///
/// The modes are intentionally separate views with their own
/// MapKit context: Locations and My country need a
/// `UIViewRepresentable<MKMapView>` for proper cluster animations,
/// Countries uses iOS 17 SwiftUI `Map { MapPolygon(...) }`.
public enum GeoMapMode: String, CaseIterable, Identifiable, Sendable, Hashable {
    case locations
    case myCountry
    case countries

    public var id: String { rawValue }

    /// Modes the switcher offers, in display order.
    public static let available: [GeoMapMode] = [.locations, .countries]

    /// SF Symbol used by the floating mode pill (D29).
    public var symbolName: String {
        switch self {
        case .locations: return "mappin.and.ellipse"
        case .myCountry: return "building.2.fill"
        case .countries: return "globe.europe.africa.fill"
        }
    }

    /// String-catalog key for the mode label.
    public var localizationKey: String {
        switch self {
        case .locations: return "geoMap.mode.locations"
        case .myCountry: return "geoMap.mode.myCountry"
        case .countries: return "geoMap.mode.countries"
        }
    }
}

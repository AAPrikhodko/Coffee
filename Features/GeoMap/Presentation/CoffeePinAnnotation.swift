import Foundation
import MapKit

/// `MKAnnotation` wrapper around a `GeoMapPin`. Keeping the bridging
/// in its own file (rather than letting `LocationsMapView` carry it
/// inline) lets the cluster-view subclass talk in `CoffeePinAnnotation`
/// directly when introspecting members for E1 dominant-drink tinting.
///
/// `NSObject` because MapKit's annotation registry is `NSObject`-based
/// and any non-NSObject conformance would need an opaque wrapper at
/// every call site.
public final class CoffeePinAnnotation: NSObject, MKAnnotation {

    /// Pure-domain payload. Read by the annotation view to render
    /// drink-type colour (E1) and the camera-badge (E2) without
    /// reaching back into the view model.
    public let pin: GeoMapPin

    /// Cluster grouping bucket — set on every annotation so MapKit
    /// can fold overlapping pins into a single
    /// `MKClusterAnnotation` automatically. We keep one identifier
    /// for all coffee pins; the cluster view introspects member
    /// pins to decide colour / count rendering.
    public static let clusteringIdentifier: String = "coffeePins"

    /// MKAnnotation requires `coordinate`. Lifted off the
    /// `Coordinates` value once at construction; pins are immutable
    /// post-build (we re-create rather than mutate when the records
    /// stream pushes a new snapshot).
    public let coordinate: CLLocationCoordinate2D

    /// Pin title surfaced in the system callout fallback. The full
    /// custom callout lives in C60 — for C59 v1 (no tap handler
    /// yet) the system callout never opens, but having the title
    /// populated keeps VoiceOver labels reasonable from day one.
    public let title: String?

    /// Pin subtitle (city / country). Same VoiceOver rationale.
    public let subtitle: String?

    public init(pin: GeoMapPin) {
        self.pin = pin
        self.coordinate = pin.coordinates.clCoordinate
        if let city = pin.cityName, !city.isEmpty {
            self.title = city
        } else if let country = pin.countryCode {
            self.title = country
        } else {
            self.title = nil
        }
        self.subtitle = pin.countryCode
        super.init()
    }
}

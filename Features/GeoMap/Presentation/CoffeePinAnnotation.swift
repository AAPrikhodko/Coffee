import Foundation
import MapKit

/// `MKAnnotation` wrapper around a `GeoMapPin` + pre-resolved
/// callout copy.
///
/// Why pre-resolved strings (and not late lookup at tap time)
/// ----------------------------------------------------------
///
/// MapKit only renders an annotation's `title` / `subtitle` from the
/// values it had at `viewFor(annotation:)` registration. Computing
/// them on-demand inside the delegate would require us to mutate
/// the annotation post-registration and rebroadcast via KVO, which
/// MapKit handles inconsistently across platforms. Building the
/// strings up-front on the VM thread keeps the callout instant on
/// tap.
///
/// `NSObject` because MapKit's annotation registry is `NSObject`-
/// based and any non-NSObject conformance would need an opaque
/// wrapper at every call site.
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

    /// Top callout line — resolved drink-type display name (C60).
    /// `MKAnnotation.title` is a read-only `String?` protocol
    /// requirement; surfacing it as a stored property is the
    /// canonical UIKit pattern.
    public let title: String?

    /// Bottom callout line — `place.name · city` style. C60.
    public let subtitle: String?

    public init(display: GeoMapPinDisplay) {
        self.pin = display.pin
        self.coordinate = display.pin.coordinates.clCoordinate
        self.title = display.title
        self.subtitle = display.subtitle
        super.init()
    }
}

// MARK: - Refresh fingerprint

extension CoffeePinAnnotation {

    /// Stable signature of the visual state this annotation depends
    /// on. Coordinator compares it across re-syncs to decide whether
    /// the existing annotation can be kept (no rebuild) or replaced
    /// (when the user e.g. renamed a custom drink type and the
    /// callout title is stale).
    ///
    /// Coordinates aren't part of the fingerprint — coordinate
    /// changes go through their own diff branch (annotations move,
    /// they don't get rebuilt).
    public var refreshFingerprint: String {
        // Compose a small string. Stringly-typed but cheap to
        // compare; alternative would be a hashable struct, but the
        // diff loop only needs equality, not order.
        let titlePart = title ?? ""
        let subtitlePart = subtitle ?? ""
        let photoPart = pin.hasPhoto ? "1" : "0"
        return "\(pin.drinkTypeID)|\(titlePart)|\(subtitlePart)|\(photoPart)"
    }
}

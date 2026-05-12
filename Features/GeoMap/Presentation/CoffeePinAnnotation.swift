import Foundation
import MapKit

/// `MKAnnotation` wrapper around a `GeoMapPin` (C59 + C60 polish v1).
///
/// Why no title / subtitle
/// -----------------------
///
/// Phase 6 chose **"pin without callout"** as the C60 polish v1 UX:
/// tap on a pin opens the records-sheet directly, with no
/// intermediate floating bubble. That removes the standard MapKit
/// callout from the entire interaction, so this annotation is
/// pure data — coordinate + pin payload, no string accessors.
///
/// Returning `nil` for `title`/`subtitle` is explicit (the protocol
/// is `String?`-typed); MapKit treats it as "no callout text" and
/// pairs that with our `canShowCallout = false` on the annotation
/// view to keep the balloon entirely suppressed.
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

    public init(pin: GeoMapPin) {
        self.pin = pin
        self.coordinate = pin.coordinates.clCoordinate
        super.init()
    }
}

// MARK: - Refresh fingerprint

extension CoffeePinAnnotation {

    /// Stable signature of the visual state this annotation
    /// depends on. Coordinator compares it across re-syncs to
    /// decide whether the existing annotation can be kept (no
    /// rebuild) or replaced (when the user e.g. flipped the
    /// `hasPhoto` flag by uploading a photo).
    ///
    /// Coordinates aren't part of the fingerprint — coordinate
    /// changes go through their own diff branch (annotations move,
    /// they don't get rebuilt). drinkTypeID is included because
    /// the marker is tinted by it (E1).
    public var refreshFingerprint: String {
        let photoPart = pin.hasPhoto ? "1" : "0"
        return "\(pin.drinkTypeID)|\(photoPart)"
    }
}

import SwiftUI
import MapKit

/// SwiftUI bridge for the Locations mode of the GeoMap tab (C59).
///
/// Why a UIKit bridge (and not pure SwiftUI `Map(position:)`)
/// ----------------------------------------------------------
///
/// iOS 17's SwiftUI `Map` doesn't expose `MKClusterAnnotation` —
/// pins overlap with no animated "explosion" on zoom-in, and tap
/// handling on overlapping pins is unreliable. Apple Maps and
/// Find My both ship the UIKit-clustered behaviour; matching that
/// fidelity is the whole reason Phase 6's plan picks D27 = UIKit
/// bridge. Countries mode (C61) stays pure SwiftUI because polygon
/// overlays don't need clustering at all.
///
/// What's wired in C59 v1
/// ----------------------
///
/// - Annotations diffed against `viewModel.pins` on every body
///   re-render (cheap O(N+M) reconcile by `pin.id`).
/// - `MKMarkerAnnotationView` for individual pins, tinted via
///   `AppPalette.drinkColor(token:)` (E1 progressive enhancement).
/// - `MKMarkerAnnotationView` cluster glyph showing count (E1
///   neutral brand colour when members span multiple drink types).
/// - User-location dot via `mapView.showsUserLocation = true` (E4).
/// - First non-empty `pins` snapshot triggers `zoomToFit` once;
///   later snapshots don't auto-recenter (the user's pan / zoom
///   wins after the first frame, matching Apple Maps behaviour).
///
/// What's deliberately deferred
/// ----------------------------
///
/// - **Pin / cluster tap handling** — tap is wired to MapKit's
///   default selection (visual highlight only). Routing the tap
///   into `viewModel.presentRecord(_:)` lands in C60 where we
///   also build the Apple-Maps-style callout + bottom sheet.
/// - **E2 camera-badge** — overlaying a `camera.fill` 10pt badge
///   on a `MKMarkerAnnotationView` requires composited glyph
///   imagery; C60 ships it together with the callout fly-out
///   (the badge is the affordance hint that "tap me opens more").
/// - **E3 long-press → Add coffee here** — lives in C65 next to
///   the floating CTA so both Add-coffee paths are wired together.
/// - **Initial-zoom fallbacks** (D33: user location → world view
///   when `pins.isEmpty`). For C59 v1 we just stay on MapKit's
///   default region when there are no pins. Empty-state polish
///   ships in C65.
public struct LocationsMapView: UIViewRepresentable {

    /// Live VM read-only — we observe `viewModel.pins`. The view
    /// is `@Observable`-aware (the parent reads the property and
    /// passes a snapshot down), so this view doesn't have to hold
    /// `@Bindable` itself.
    private let pins: [GeoMapPin]

    public init(pins: [GeoMapPin]) {
        self.pins = pins
    }

    // MARK: - UIViewRepresentable

    public func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.delegate = context.coordinator

        // Standard map config matches Apple Maps default. We turn
        // off pitch + rotation so the map stays glyph-readable
        // without users discovering the gestures by accident.
        mapView.isPitchEnabled = false
        mapView.isRotateEnabled = false

        // Drop traffic / POIs — the user's own pins are the focus.
        let config = MKStandardMapConfiguration(elevationStyle: .flat)
        config.pointOfInterestFilter = .excludingAll
        config.showsTraffic = false
        mapView.preferredConfiguration = config
        mapView.showsBuildings = false

        // E4: user-location dot. Permission was already requested in
        // Phase 1's PermissionsFlow, and Info.plist's
        // NSLocationWhenInUseUsageDescription is configured. If the
        // user denied location, MapKit silently shows nothing —
        // that's the desired behaviour (we don't hassle them with
        // a banner here).
        mapView.showsUserLocation = true

        // Annotation view registration — Apple's recommended
        // pattern is `register(_:forAnnotationViewWithReuseIdentifier:)`
        // so dequeue is O(1) per pan.
        mapView.register(
            CoffeePinAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: CoffeePinAnnotationView.reuseIdentifier
        )
        mapView.register(
            CoffeeClusterAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: CoffeeClusterAnnotationView.reuseIdentifier
        )

        return mapView
    }

    public func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.sync(pins: pins, mapView: mapView)
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - Coordinator

    /// Holds the diffing + initial-zoom state across re-renders.
    /// The view itself is value-type and recreated cheaply, so
    /// per-render state lives here.
    public final class Coordinator: NSObject, MKMapViewDelegate {

        /// Fast id → annotation index for the diff pass. Letting
        /// MapKit re-add annotations every frame would re-trigger
        /// drop animations; diffing keeps the visual stable.
        private var annotationsByID: [UUID: CoffeePinAnnotation] = [:]

        /// `false` until we've fitted the camera to the first
        /// non-empty pin set. Subsequent updates leave the camera
        /// alone — the user's manual pan / zoom outranks
        /// auto-fit, the same way Apple Maps doesn't snap you back
        /// to your current location after you've moved the camera.
        private var hasPerformedInitialZoom = false

        /// Reconciles `mapView.annotations` with `pins`:
        ///
        /// 1. Insert any pin whose id is new.
        /// 2. Move any pin whose coordinate changed (rare —
        ///    coordinates are immutable on a Record once saved,
        ///    but we handle the case for completeness).
        /// 3. Remove any annotation whose id is no longer in
        ///    `pins` (record deleted).
        /// 4. Trigger `zoomToFit` once on the first non-empty
        ///    snapshot.
        ///
        /// Cost: O(N + M) where N = current annotations and M =
        /// new pins. With ≤ a few thousand pins this runs in
        /// well under a frame.
        @MainActor
        func sync(pins: [GeoMapPin], mapView: MKMapView) {
            let incomingByID = Dictionary(uniqueKeysWithValues: pins.map { ($0.id, $0) })

            // 1. + 2. Insert / update.
            var added: [CoffeePinAnnotation] = []
            for pin in pins {
                if let existing = annotationsByID[pin.id] {
                    if existing.coordinate.latitude != pin.coordinates.latitude
                        || existing.coordinate.longitude != pin.coordinates.longitude {
                        // Coordinate moved — replace (annotations
                        // are immutable in our model).
                        mapView.removeAnnotation(existing)
                        let replacement = CoffeePinAnnotation(pin: pin)
                        annotationsByID[pin.id] = replacement
                        added.append(replacement)
                    }
                    // else: same pin in same place, no-op.
                } else {
                    let annotation = CoffeePinAnnotation(pin: pin)
                    annotationsByID[pin.id] = annotation
                    added.append(annotation)
                }
            }
            if !added.isEmpty {
                mapView.addAnnotations(added)
            }

            // 3. Remove annotations no longer in `pins`.
            var removed: [CoffeePinAnnotation] = []
            for (id, annotation) in annotationsByID where incomingByID[id] == nil {
                annotationsByID.removeValue(forKey: id)
                removed.append(annotation)
            }
            if !removed.isEmpty {
                mapView.removeAnnotations(removed)
            }

            // 4. First-frame zoom-to-fit.
            if !hasPerformedInitialZoom, !pins.isEmpty {
                hasPerformedInitialZoom = true
                let region = Self.regionFitting(pins: pins)
                mapView.setRegion(region, animated: false)
            }
        }

        // MARK: - MKMapViewDelegate

        public func mapView(
            _ mapView: MKMapView,
            viewFor annotation: MKAnnotation
        ) -> MKAnnotationView? {
            // User-location dot — let MapKit render the system blue
            // pulse; we only customise our own annotations.
            if annotation is MKUserLocation { return nil }

            if let cluster = annotation as? MKClusterAnnotation {
                let view = mapView.dequeueReusableAnnotationView(
                    withIdentifier: CoffeeClusterAnnotationView.reuseIdentifier,
                    for: cluster
                )
                view.annotation = cluster
                return view
            }

            if let coffeePin = annotation as? CoffeePinAnnotation {
                let view = mapView.dequeueReusableAnnotationView(
                    withIdentifier: CoffeePinAnnotationView.reuseIdentifier,
                    for: coffeePin
                )
                view.annotation = coffeePin
                return view
            }

            return nil
        }

        // MARK: - Initial zoom helpers

        /// Computes a region that fits every pin with a small
        /// padding factor (1.4×). Single-pin case falls back to a
        /// 1km-wide span so the user sees neighbourhood context
        /// rather than a globe-zoom default.
        static func regionFitting(pins: [GeoMapPin]) -> MKCoordinateRegion {
            precondition(!pins.isEmpty, "regionFitting requires at least one pin")

            if pins.count == 1, let only = pins.first {
                return MKCoordinateRegion(
                    center: only.coordinates.clCoordinate,
                    latitudinalMeters: 1_000,
                    longitudinalMeters: 1_000
                )
            }

            let lats = pins.map(\.coordinates.latitude)
            let lons = pins.map(\.coordinates.longitude)
            // Force-unwrap is safe — non-empty checked above.
            let minLat = lats.min()!
            let maxLat = lats.max()!
            let minLon = lons.min()!
            let maxLon = lons.max()!
            let center = CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLon + maxLon) / 2
            )
            // 1.4× padding factor mirrors what Apple Maps applies
            // to "show all" actions; degrees-based span is fine for
            // the world / continent scales we operate at — the
            // curvature error is well under one pixel of pan.
            let span = MKCoordinateSpan(
                latitudeDelta: max(maxLat - minLat, 0.05) * 1.4,
                longitudeDelta: max(maxLon - minLon, 0.05) * 1.4
            )
            return MKCoordinateRegion(center: center, span: span)
        }
    }
}

// MARK: - Pin annotation view

/// Custom warm pin used for an individual coffee record.
///
/// `MKMarkerAnnotationView` (vs raw `MKAnnotationView`) gives us
/// Apple's standard balloon shape, drop animation, and selection
/// halo for free — we only customise tint + glyph. E2 (camera
/// badge for records with photos) lands in C60 next to the
/// callout fly-out.
final class CoffeePinAnnotationView: MKMarkerAnnotationView {

    static let reuseIdentifier: String = "CoffeePinAnnotationView"

    override var annotation: MKAnnotation? {
        didSet { configure() }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        // Cluster opt-in.
        clusteringIdentifier = CoffeePinAnnotation.clusteringIdentifier
        configure()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    private func configure() {
        guard let coffeePin = annotation as? CoffeePinAnnotation else { return }

        // E1: per-drink-type tint. Falls back to brandPrimary via
        // `AppPalette.drinkColor(token:)`'s default branch (returns
        // `brandAccent`) for unknown / custom drink ids — that's
        // the same fallback policy Charts donut uses.
        markerTintColor = UIColor(AppPalette.drinkColor(token: coffeePin.pin.drinkTypeID))
        glyphImage = UIImage(systemName: "cup.and.saucer.fill")

        // Standard MapKit balloon already pops with a drop
        // animation when `animatesWhenAdded == true` — keep that.
        animatesWhenAdded = true
        canShowCallout = false  // C60 wires the custom callout
    }
}

// MARK: - Cluster annotation view

/// Cluster view — shown by MapKit when overlapping
/// `CoffeePinAnnotation`s collapse together at the current zoom.
///
/// Tint policy mirrors E1: when every member of the cluster
/// shares a single `drinkTypeID`, we tint the cluster with that
/// drink's accent so the user reads "10 espressos in the same
/// area" at a glance. Mixed clusters fall back to the neutral
/// brand colour.
final class CoffeeClusterAnnotationView: MKMarkerAnnotationView {

    static let reuseIdentifier: String = "CoffeeClusterAnnotationView"

    override var annotation: MKAnnotation? {
        didSet { configure() }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        configure()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    private func configure() {
        guard let cluster = annotation as? MKClusterAnnotation else { return }

        // Pull every member that's a CoffeePinAnnotation. MapKit's
        // own cluster builder only ever folds matching
        // clusteringIdentifier annotations, so in practice
        // `memberAnnotations` is 100% CoffeePinAnnotations — we
        // still compactMap defensively.
        let coffeePins = cluster.memberAnnotations.compactMap { $0 as? CoffeePinAnnotation }
        let drinkTypeIDs = Set(coffeePins.map(\.pin.drinkTypeID))

        if drinkTypeIDs.count == 1, let single = drinkTypeIDs.first {
            markerTintColor = UIColor(AppPalette.drinkColor(token: single))
        } else {
            markerTintColor = UIColor(AppPalette.brandPrimary)
        }

        // MarkerAnnotationView automatically shows the count
        // glyph "N" for clusters; no need to override `glyphText`.
        glyphImage = UIImage(systemName: "cup.and.saucer.fill")

        animatesWhenAdded = true
        canShowCallout = false
    }
}

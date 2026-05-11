import SwiftUI
import MapKit

/// SwiftUI bridge for the Locations mode of the GeoMap tab (C59 + C60).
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
/// What's wired in C59 → C60
/// -------------------------
///
/// - **Diff** annotations against `displays` on every body
///   re-render (cheap O(N+M) reconcile by `pin.id` + fingerprint).
/// - **`MKMarkerAnnotationView`** for individual pins, tinted via
///   `AppPalette.drinkColor(token:)` (E1).
/// - **`MKMarkerAnnotationView` cluster** glyph showing count
///   (single-tint when all members share a drink type, else
///   neutral brand).
/// - **User-location dot** via `mapView.showsUserLocation = true`
///   (E4).
/// - **First non-empty `displays` snapshot** triggers `zoomToFit`
///   once; later snapshots don't auto-recenter (the user's pan /
///   zoom wins after the first frame, matching Apple Maps).
/// - **C60: callout on pin tap** — Apple's standard balloon shows
///   `display.title` + `display.subtitle` with a system
///   `detailDisclosure` chevron on the right. Tapping the chevron
///   fires `onPresentRecord(pin.id)`, opening the bottom sheet.
/// - **C60: E2 camera-badge** — pins whose underlying record has at
///   least one photo (`pin.hasPhoto`) get a 12pt `camera.fill`
///   subview pinned to the top-right of the marker, so the user
///   can scan a cluster of pins for "where are my photo memories"
///   at a glance without opening every callout.
///
/// What's deliberately deferred
/// ----------------------------
///
/// - **Cluster tap → custom callout** — clusters use MapKit's
///   built-in zoom-in behaviour (tap → camera animates to the
///   cluster's bounding box, members spread). No need to override
///   for a clean Apple-Maps-style UX.
/// - **Apple-Maps-style detail callout** with photo thumbnail
///   inline. The standard MKMarker callout is good enough for v1
///   and avoids tangling with `UIHostingConfiguration` inside a
///   `MKAnnotationView` (which has its own quirks). A polish step
///   can swap it for a hosting-controller callout later if smoke
///   reveals demand.
/// - **E3 long-press → "Add coffee here"** — lives in C65 next to
///   the floating CTA so both Add-coffee paths are wired together.
/// - **Initial-zoom fallbacks** (D33: user location → world view
///   when `displays.isEmpty`). For now we just stay on MapKit's
///   default region when there are no pins. Empty-state polish
///   ships in C65.
public struct LocationsMapView: UIViewRepresentable {

    /// Pre-resolved pin + callout copy. Built in `GeoMapTabView`
    /// (where `appCatalogs` and `customDrinkTypes` are in scope)
    /// so this view stays single-purpose: render the bridge.
    private let displays: [GeoMapPinDisplay]

    /// Disclosure-tap callback — fires with the underlying
    /// `GeoMapPin.id`. Wire this to
    /// `viewModel.presentRecord(byID:)`.
    private let onPresentRecord: (UUID) -> Void

    public init(
        displays: [GeoMapPinDisplay],
        onPresentRecord: @escaping (UUID) -> Void
    ) {
        self.displays = displays
        self.onPresentRecord = onPresentRecord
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
        // Forward the latest callback every frame — `@escaping`
        // captures stay fresh because the parent rebuilds them on
        // each VM publish. Equivalent to assigning a `@State` on a
        // SwiftUI Map's tap modifier.
        context.coordinator.onPresentRecord = onPresentRecord
        context.coordinator.sync(displays: displays, mapView: mapView)
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - Coordinator

    /// Holds the diffing + initial-zoom state across re-renders.
    /// The view itself is value-type and recreated cheaply, so
    /// per-render state lives here.
    public final class Coordinator: NSObject, MKMapViewDelegate {

        /// Replaced every frame from `updateUIView`. Storage on the
        /// Coordinator instead of capturing in delegate closures
        /// because UIKit delegate methods are protocol-shaped, not
        /// closure-shaped — there's no per-call seam to inject the
        /// latest binding.
        var onPresentRecord: ((UUID) -> Void) = { _ in }

        /// Fast id → annotation index for the diff pass. Letting
        /// MapKit re-add annotations every frame would re-trigger
        /// drop animations; diffing keeps the visual stable.
        private var annotationsByID: [UUID: CoffeePinAnnotation] = [:]

        /// `false` until we've fitted the camera to the first
        /// non-empty display set. Subsequent updates leave the
        /// camera alone — the user's manual pan / zoom outranks
        /// auto-fit, the same way Apple Maps doesn't snap you back
        /// to your current location after you've moved the camera.
        private var hasPerformedInitialZoom = false

        /// Reconciles `mapView.annotations` with `displays`:
        ///
        /// 1. Insert any pin whose id is new.
        /// 2. **Replace** any pin whose `refreshFingerprint`
        ///    changed — covers callout-string changes (custom
        ///    drink rename, place name update) and the
        ///    `hasPhoto` flag flipping.
        /// 3. Move any pin whose coordinate changed (rare, but
        ///    handled for completeness).
        /// 4. Remove any annotation whose id is no longer in
        ///    `displays` (record deleted).
        /// 5. Trigger `zoomToFit` once on the first non-empty
        ///    snapshot.
        ///
        /// Cost: O(N + M) where N = current annotations and M =
        /// new displays. With ≤ a few thousand pins this runs in
        /// well under a frame.
        @MainActor
        func sync(displays: [GeoMapPinDisplay], mapView: MKMapView) {
            let incomingByID = Dictionary(uniqueKeysWithValues: displays.map { ($0.pin.id, $0) })

            // 1. + 2. + 3. Insert / refresh / move.
            var added: [CoffeePinAnnotation] = []
            for display in displays {
                let pin = display.pin
                let candidate = CoffeePinAnnotation(display: display)
                if let existing = annotationsByID[pin.id] {
                    let coordinateChanged =
                        existing.coordinate.latitude != pin.coordinates.latitude
                        || existing.coordinate.longitude != pin.coordinates.longitude
                    let fingerprintChanged =
                        existing.refreshFingerprint != candidate.refreshFingerprint
                    if coordinateChanged || fingerprintChanged {
                        // Rebuild rather than mutate — title /
                        // subtitle are `let`s for KVO simplicity,
                        // and annotations are cheap to recreate.
                        mapView.removeAnnotation(existing)
                        annotationsByID[pin.id] = candidate
                        added.append(candidate)
                    }
                    // else: identical pin, no-op (preserves the
                    // current selection / callout state).
                } else {
                    annotationsByID[pin.id] = candidate
                    added.append(candidate)
                }
            }
            if !added.isEmpty {
                mapView.addAnnotations(added)
            }

            // 4. Remove annotations no longer in `displays`.
            var removed: [CoffeePinAnnotation] = []
            for (id, annotation) in annotationsByID where incomingByID[id] == nil {
                annotationsByID.removeValue(forKey: id)
                removed.append(annotation)
            }
            if !removed.isEmpty {
                mapView.removeAnnotations(removed)
            }

            // 5. First-frame zoom-to-fit.
            if !hasPerformedInitialZoom, !displays.isEmpty {
                hasPerformedInitialZoom = true
                let region = Self.regionFitting(displays: displays)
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

        /// C60: tap on the right `detailDisclosure` chevron in the
        /// callout opens the per-record bottom sheet. Cluster
        /// callouts don't surface a disclosure — clusters tap-to-
        /// zoom natively.
        public func mapView(
            _ mapView: MKMapView,
            annotationView view: MKAnnotationView,
            calloutAccessoryControlTapped control: UIControl
        ) {
            guard let coffeePin = view.annotation as? CoffeePinAnnotation else { return }
            // Deselect first so MapKit closes the callout on the
            // way out — otherwise it lingers behind the sheet
            // until the user taps elsewhere on the map.
            mapView.deselectAnnotation(coffeePin, animated: true)
            onPresentRecord(coffeePin.pin.id)
        }

        // MARK: - Initial zoom helpers

        /// Computes a region that fits every pin with a small
        /// padding factor (1.4×). Single-pin case falls back to a
        /// 1km-wide span so the user sees neighbourhood context
        /// rather than a globe-zoom default.
        static func regionFitting(displays: [GeoMapPinDisplay]) -> MKCoordinateRegion {
            precondition(!displays.isEmpty, "regionFitting requires at least one display")

            let pins = displays.map(\.pin)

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
/// halo for free — we only customise tint + glyph + add a small
/// camera badge subview when the record has photos (E2).
final class CoffeePinAnnotationView: MKMarkerAnnotationView {

    static let reuseIdentifier: String = "CoffeePinAnnotationView"

    /// Pinned to the top-right of the marker bubble when the pin's
    /// record has at least one photo (E2). Built lazily on first
    /// use; toggled visible / hidden in `configure()` so dequeued
    /// views don't carry stale state from a previous pin.
    private lazy var cameraBadgeView: UIImageView = {
        let symbol = UIImage(
            systemName: "camera.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        )
        let imageView = UIImageView(image: symbol)
        imageView.tintColor = UIColor(AppPalette.brandPrimary)
        imageView.contentMode = .center
        imageView.frame = CGRect(x: 0, y: 0, width: 16, height: 16)
        // Cream badge background with a subtle ring so the camera
        // glyph stays legible against any drink-coloured marker.
        imageView.backgroundColor = UIColor(AppPalette.background)
        imageView.layer.cornerRadius = 8
        imageView.layer.borderColor = UIColor(AppPalette.background).cgColor
        imageView.layer.borderWidth = 1.5
        imageView.layer.masksToBounds = true
        imageView.isHidden = true
        return imageView
    }()

    override var annotation: MKAnnotation? {
        didSet { configure() }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        // Cluster opt-in.
        clusteringIdentifier = CoffeePinAnnotation.clusteringIdentifier
        addSubview(cameraBadgeView)
        // Marker bubble is roughly 32×40pt. The badge sits at the
        // top-right of the bubble (i.e. on the round head, not on
        // the teardrop tail — the tail points down).
        cameraBadgeView.frame = CGRect(x: 18, y: -2, width: 16, height: 16)
        configure()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    /// Reset state for the dequeue cycle — Apple's docs explicitly
    /// recommend overriding this on annotation views to avoid
    /// stale visual state when MapKit recycles a view from a
    /// previous annotation.
    override func prepareForReuse() {
        super.prepareForReuse()
        cameraBadgeView.isHidden = true
        rightCalloutAccessoryView = nil
        leftCalloutAccessoryView = nil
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

        // C60: enable the standard MKMarker callout. The right
        // disclosure chevron tells the user "tap me for more"; we
        // route that tap into the bottom sheet via the Coordinator
        // delegate method.
        canShowCallout = true
        rightCalloutAccessoryView = UIButton(type: .detailDisclosure)

        // E2: camera badge for pins whose record carries photos.
        cameraBadgeView.isHidden = !coffeePin.pin.hasPhoto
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
        // Cluster tap → MapKit's built-in zoom-in. No callout:
        // there's no single record to surface, and the standard
        // zoom-explosion is the affordance the user expects from
        // Apple Maps / Find My.
        canShowCallout = false
    }
}

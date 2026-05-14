import SwiftUI
import MapKit

/// SwiftUI bridge for the Locations mode of the GeoMap tab
/// (C59 + C60 + C60 polish v1).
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
/// What's wired (after C60 polish v1)
/// ----------------------------------
///
/// - **Diff** annotations against `pins` on every body re-render
///   (cheap O(N+M) reconcile by `pin.id` + fingerprint).
/// - **`MKMarkerAnnotationView`** for individual pins, tinted via
///   `AppPalette.drinkColor(token:)` (E1).
/// - **`MKMarkerAnnotationView` cluster** glyph showing count
///   (single-tint when all members share a drink type, else
///   neutral brand).
/// - **User-location dot** via `mapView.showsUserLocation = true`
///   (E4).
/// - **First non-empty `pins` snapshot** triggers `zoomToFit`
///   once; later snapshots don't auto-recenter.
/// - **Pin tap → directly opens the records sheet** (C60 polish
///   v1 chose "no callout"). MapKit selects the annotation, we
///   deselect immediately and call `onPresentRecord(pin.id)`.
/// - **Cluster tap → animated zoom-in** to the cluster's
///   bounding rect when the members are spatially separable;
///   when the members share (near-)identical coordinates (GPS
///   overlap) we fall back to `onPresentClusterRecords([id])` so
///   the records sheet opens with all of them.
/// - **E2 camera-badge** — pins whose underlying record has at
///   least one photo (`pin.hasPhoto`) get a 16pt cream-bordered
///   `camera.fill` subview pinned to the top-right of the
///   marker (round head, not the teardrop tail).
/// - **Imperative actions** (recenter to fit all, center on user
///   location, swap map style) — parent SwiftUI view drives them
///   via increment-counter triggers (`recenterTrigger`,
///   `centerOnUserTrigger`) and the `mapStyle` binding. See the
///   `Coordinator.applyTriggersIfChanged` helper.
/// - **E3 long-press on empty map** (C65c) — a
///   `UILongPressGestureRecognizer` installed on the map view
///   fires `onLongPressEmptyMap(_:)` with the touched coordinate
///   when the press lands somewhere with no annotation under it.
///   Annotation-overlapping presses are intentionally ignored so
///   we don't shadow the existing C60 cluster context-menu
///   (`UIContextMenuInteraction` on `CoffeeClusterAnnotationView`)
///   — the parent decides what to do with the coordinate (current
///   behaviour: drop a preview pin via `previewLongPressCoordinate`
///   and present a "Add coffee here?" half-sheet).
public struct LocationsMapView: UIViewRepresentable {

    /// Live snapshot of pins. Built in `GeoMapTabView` from
    /// `viewModel.pins` (which itself derives from records).
    private let pins: [GeoMapPin]

    /// Single-record sheet driver. Fires with the underlying
    /// `GeoMapPin.id` on pin tap.
    private let onPresentRecord: (UUID) -> Void

    /// Multi-record sheet driver. Fires with the cluster's member
    /// pin ids when cluster members can't be visually separated
    /// any further (GPS-overlap fallback).
    private let onPresentClusterRecords: ([UUID]) -> Void

    /// Imperative "fit all pins" trigger. Parent SwiftUI view
    /// increments the counter to request an animated `setRegion`
    /// to the bounding box of all pins.
    private let recenterTrigger: Int

    /// Imperative "center on user location" trigger. Same
    /// increment-counter contract; fires only when the user has
    /// granted location permission and `mapView.userLocation`
    /// has a real coordinate.
    private let centerOnUserTrigger: Int

    /// Live binding for the standard / hybrid map style toggle.
    private let mapStyle: GeoMapStyle

    /// E3 long-press callback (C65c). Fired with the
    /// `Location.Coordinates` underneath the press **only when**
    /// the press lands on empty map (no annotation hit-tested at
    /// the touch point). Press-on-cluster falls through to the
    /// existing C60 context-menu interaction.
    private let onLongPressEmptyMap: (Location.Coordinates) -> Void

    /// Optional preview annotation coordinate (C65c). When non-`nil`
    /// the coordinator drops a single `LongPressPreviewAnnotation`
    /// on the map (brand-tinted "+" marker) so the user sees
    /// exactly where their long-press landed while the
    /// confirmation sheet is up. Setting it back to `nil` removes
    /// the annotation.
    private let previewLongPressCoordinate: Location.Coordinates?

    public init(
        pins: [GeoMapPin],
        mapStyle: GeoMapStyle,
        recenterTrigger: Int,
        centerOnUserTrigger: Int,
        previewLongPressCoordinate: Location.Coordinates? = nil,
        onPresentRecord: @escaping (UUID) -> Void,
        onPresentClusterRecords: @escaping ([UUID]) -> Void,
        onLongPressEmptyMap: @escaping (Location.Coordinates) -> Void = { _ in }
    ) {
        self.pins = pins
        self.mapStyle = mapStyle
        self.recenterTrigger = recenterTrigger
        self.centerOnUserTrigger = centerOnUserTrigger
        self.previewLongPressCoordinate = previewLongPressCoordinate
        self.onPresentRecord = onPresentRecord
        self.onPresentClusterRecords = onPresentClusterRecords
        self.onLongPressEmptyMap = onLongPressEmptyMap
    }

    // MARK: - UIViewRepresentable

    public func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.delegate = context.coordinator

        // Standard map config matches Apple Maps default. Pitch /
        // rotation off keep glyphs readable without users
        // discovering the gestures by accident.
        mapView.isPitchEnabled = false
        mapView.isRotateEnabled = false

        // E4: user-location dot. If the user denied location,
        // MapKit silently shows nothing — no banner, no nag.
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
        mapView.register(
            LongPressPreviewAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: LongPressPreviewAnnotationView.reuseIdentifier
        )

        // C65c — E3 long-press on empty map. We install our own
        // `UILongPressGestureRecognizer` instead of relying on
        // `MKMapView.addOverlay` etc. because:
        // - The annotation-overlap gate is a hit-test against
        //   visible MKAnnotationViews; SwiftUI gestures on a
        //   `MapReader` don't see `MKMapView`'s subview tree.
        // - Cluster long-press is already wired via
        //   `UIContextMenuInteraction` on the cluster view itself
        //   (C60 polish v1.3); UIKit's responder chain naturally
        //   gives that interaction precedence over a recognizer
        //   installed on the map view, so the two never fight.
        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        // Apple Maps "Mark My Location" feels right around 0.45 s
        // — short enough to be discoverable, long enough not to
        // fire during a sloppy pan-start. Default 0.5 s also works
        // but 0.45 reads slightly snappier on a real device.
        longPress.minimumPressDuration = 0.45
        // Allow pan to take over if the user starts moving — we
        // only act on `.began`, so a quick drag after press still
        // lets the gesture recognise but won't open the sheet
        // because we haven't fired yet (drag → recognizer
        // cancels). Keep delaysTouchesBegan off so map pan still
        // feels native.
        mapView.addGestureRecognizer(longPress)

        applyMapStyle(mapStyle, to: mapView)
        context.coordinator.lastAppliedStyle = mapStyle

        return mapView
    }

    public func updateUIView(_ mapView: MKMapView, context: Context) {
        // Forward the latest callbacks every frame — `@escaping`
        // captures stay fresh because the parent rebuilds them on
        // each VM publish.
        context.coordinator.onPresentRecord = onPresentRecord
        context.coordinator.onPresentClusterRecords = onPresentClusterRecords
        context.coordinator.onLongPressEmptyMap = onLongPressEmptyMap
        context.coordinator.sync(pins: pins, mapView: mapView)
        context.coordinator.syncLongPressPreview(
            coordinate: previewLongPressCoordinate,
            mapView: mapView
        )

        if context.coordinator.lastAppliedStyle != mapStyle {
            applyMapStyle(mapStyle, to: mapView)
            context.coordinator.lastAppliedStyle = mapStyle
        }

        context.coordinator.applyTriggersIfChanged(
            recenter: recenterTrigger,
            centerOnUser: centerOnUserTrigger,
            pins: pins,
            mapView: mapView
        )
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - Map style

    /// Swap `preferredConfiguration` to the requested style.
    /// Standard + hybrid are the two iOS-Maps-style options users
    /// recognise — terrain / satellite-only would add little for
    /// a coffee log. POI/traffic stay off in both modes so the
    /// user's own pins are never visually drowned.
    private func applyMapStyle(_ style: GeoMapStyle, to mapView: MKMapView) {
        let config: MKMapConfiguration
        switch style {
        case .standard:
            let standard = MKStandardMapConfiguration(elevationStyle: .flat)
            standard.pointOfInterestFilter = .excludingAll
            standard.showsTraffic = false
            config = standard
        case .hybrid:
            let hybrid = MKHybridMapConfiguration(elevationStyle: .flat)
            hybrid.pointOfInterestFilter = .excludingAll
            hybrid.showsTraffic = false
            config = hybrid
        }
        mapView.preferredConfiguration = config
        mapView.showsBuildings = false
    }

    // MARK: - Coordinator

    /// Holds the diffing + initial-zoom state across re-renders.
    /// The view itself is value-type and recreated cheaply, so
    /// per-render state lives here.
    public final class Coordinator: NSObject, MKMapViewDelegate {

        var onPresentRecord: ((UUID) -> Void) = { _ in }
        var onPresentClusterRecords: (([UUID]) -> Void) = { _ in }
        /// C65c — E3 long-press callback. See parent struct
        /// docs for empty-map vs annotation hit-test rules.
        var onLongPressEmptyMap: ((Location.Coordinates) -> Void) = { _ in }

        /// Fast id → annotation index for the diff pass.
        private var annotationsByID: [UUID: CoffeePinAnnotation] = [:]

        /// C65c — single live "Add coffee here" preview marker.
        /// `nil` ⇒ no preview is currently shown. The coordinator
        /// owns one optional annotation rather than a set because
        /// only one long-press preview can be active at a time
        /// (the confirmation sheet is modal w.r.t. further
        /// long-presses on the underlying map view, so a second
        /// long-press isn't reachable until the first sheet
        /// dismisses).
        private var longPressPreviewAnnotation: LongPressPreviewAnnotation?

        /// `false` until the first non-empty `pins` snapshot
        /// fires `setRegion`. Subsequent updates leave the camera
        /// alone — manual pan / zoom outranks auto-fit.
        private var hasPerformedInitialZoom = false

        /// Last trigger values seen — Coordinator reacts only when
        /// the parent's counter has incremented since last frame.
        private var lastRecenterTrigger: Int = 0
        private var lastCenterOnUserTrigger: Int = 0

        var lastAppliedStyle: GeoMapStyle = .standard

        /// Reconciles `mapView.annotations` with `pins`: insert
        /// new ids, replace stale fingerprints, move on coordinate
        /// change, remove orphans. Trigger `zoomToFit` once on the
        /// first non-empty snapshot.
        @MainActor
        func sync(pins: [GeoMapPin], mapView: MKMapView) {
            let incomingByID = Dictionary(uniqueKeysWithValues: pins.map { ($0.id, $0) })

            var added: [CoffeePinAnnotation] = []
            for pin in pins {
                let candidate = CoffeePinAnnotation(pin: pin)
                if let existing = annotationsByID[pin.id] {
                    let coordinateChanged =
                        existing.coordinate.latitude != pin.coordinates.latitude
                        || existing.coordinate.longitude != pin.coordinates.longitude
                    let fingerprintChanged =
                        existing.refreshFingerprint != candidate.refreshFingerprint
                    if coordinateChanged || fingerprintChanged {
                        mapView.removeAnnotation(existing)
                        annotationsByID[pin.id] = candidate
                        added.append(candidate)
                    }
                } else {
                    annotationsByID[pin.id] = candidate
                    added.append(candidate)
                }
            }
            if !added.isEmpty {
                mapView.addAnnotations(added)
            }

            var removed: [CoffeePinAnnotation] = []
            for (id, annotation) in annotationsByID where incomingByID[id] == nil {
                annotationsByID.removeValue(forKey: id)
                removed.append(annotation)
            }
            if !removed.isEmpty {
                mapView.removeAnnotations(removed)
            }

            if !hasPerformedInitialZoom, !pins.isEmpty {
                hasPerformedInitialZoom = true
                let region = Self.regionFitting(pins: pins)
                mapView.setRegion(region, animated: false)
            }
        }

        // MARK: - Long-press preview (C65c)

        /// Reconciles the on-map preview pin with the parent's
        /// `previewLongPressCoordinate` binding. Adds when
        /// transitioning `nil → coord`, removes when transitioning
        /// `coord → nil`, repositions when both sides are non-nil
        /// but the coordinate moved (rare — happens if the user
        /// long-presses again before dismissing the first sheet).
        @MainActor
        func syncLongPressPreview(coordinate: Location.Coordinates?, mapView: MKMapView) {
            switch (longPressPreviewAnnotation, coordinate) {
            case (nil, nil):
                return
            case let (.some(existing), nil):
                mapView.removeAnnotation(existing)
                longPressPreviewAnnotation = nil
            case let (nil, .some(coord)):
                let annotation = LongPressPreviewAnnotation(
                    coordinate: coord.clCoordinate
                )
                longPressPreviewAnnotation = annotation
                mapView.addAnnotation(annotation)
            case let (.some(existing), .some(coord)):
                let new = coord.clCoordinate
                if existing.coordinate.latitude != new.latitude
                    || existing.coordinate.longitude != new.longitude {
                    mapView.removeAnnotation(existing)
                    let replacement = LongPressPreviewAnnotation(coordinate: new)
                    longPressPreviewAnnotation = replacement
                    mapView.addAnnotation(replacement)
                }
            }
        }

        /// E3 long-press handler. Fires once per gesture on
        /// `.began`. Hit-tests the touch point against existing
        /// annotation views; returns early when one is hit so we
        /// don't shadow the cluster context-menu interaction.
        /// Otherwise: light haptic + convert touch → coordinate
        /// + invoke parent callback.
        @MainActor
        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began,
                  let mapView = recognizer.view as? MKMapView else {
                return
            }

            let touchPoint = recognizer.location(in: mapView)

            // Reject the gesture when it lands on top of any
            // visible annotation view (pin, cluster, user
            // location, our own preview marker). Cluster's
            // context-menu interaction owns that case.
            if let hit = mapView.hitTest(touchPoint, with: nil),
               isAnnotationView(hit) {
                return
            }

            let coordinate = mapView.convert(touchPoint, toCoordinateFrom: mapView)
            guard CLLocationCoordinate2DIsValid(coordinate) else { return }

            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onLongPressEmptyMap(Location.Coordinates(coordinate))
        }

        /// Walks up `view.superview` until it finds a
        /// `MKAnnotationView` (or runs out). Used by
        /// `handleLongPress` to decide whether the touch landed
        /// on an annotation.
        private func isAnnotationView(_ view: UIView) -> Bool {
            var current: UIView? = view
            while let v = current {
                if v is MKAnnotationView { return true }
                current = v.superview
            }
            return false
        }

        // MARK: - MKMapViewDelegate

        public func mapView(
            _ mapView: MKMapView,
            viewFor annotation: MKAnnotation
        ) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }

            if let preview = annotation as? LongPressPreviewAnnotation {
                let view = mapView.dequeueReusableAnnotationView(
                    withIdentifier: LongPressPreviewAnnotationView.reuseIdentifier,
                    for: preview
                )
                view.annotation = preview
                return view
            }

            if let cluster = annotation as? MKClusterAnnotation {
                let view = mapView.dequeueReusableAnnotationView(
                    withIdentifier: CoffeeClusterAnnotationView.reuseIdentifier,
                    for: cluster
                )
                view.annotation = cluster
                // C60 polish v1.3: wire long-press context menu
                // callbacks on every dequeue. Routes "Show
                // records" through the same `onPresentClusterRecords`
                // path tap-on-GPS-overlap uses, and "Zoom in"
                // through `handleClusterTap` so the menu's zoom
                // path stays in lock-step with the tap default.
                if let clusterView = view as? CoffeeClusterAnnotationView {
                    clusterView.onShowRecords = { [weak self] ids in
                        self?.onPresentClusterRecords(ids)
                    }
                    clusterView.onZoomIn = { [weak self, weak mapView] cluster in
                        guard let self, let mapView else { return }
                        self.handleClusterTap(cluster, mapView: mapView)
                    }
                }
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

        /// C60 polish v1: pin / cluster tap router. Pin → directly
        /// opens the records sheet (no callout). Cluster → animated
        /// zoom-in if members are spatially separable, otherwise
        /// fall back to a multi-record sheet (GPS-overlap case).
        public func mapView(
            _ mapView: MKMapView,
            didSelect annotation: MKAnnotation
        ) {
            // Always deselect immediately so a second tap on the
            // same annotation re-fires didSelect (MapKit otherwise
            // suppresses the second hit on a still-selected
            // annotation).
            mapView.deselectAnnotation(annotation, animated: false)

            if let pin = annotation as? CoffeePinAnnotation {
                onPresentRecord(pin.pin.id)
                return
            }

            if let cluster = annotation as? MKClusterAnnotation {
                handleClusterTap(cluster, mapView: mapView)
                return
            }
        }

        /// Apple Maps / Find My pattern: tapping a cluster zooms
        /// the camera to the cluster's bounding rect with padding
        /// so the members visually spread. When members already
        /// share (near-)identical coordinates (the user logged
        /// many coffees at the same café — same GPS pin) further
        /// zoom can't separate them, so we open the records sheet
        /// instead.
        ///
        /// Threshold: a cluster whose bounding circle is < 100m
        /// across is treated as a GPS-overlap. At that radius
        /// (~ a city block) the markers would still overlap at
        /// any reasonable zoom, so the sheet is the better
        /// affordance.
        private func handleClusterTap(_ cluster: MKClusterAnnotation, mapView: MKMapView) {
            let coffeePins = cluster.memberAnnotations.compactMap { $0 as? CoffeePinAnnotation }
            guard !coffeePins.isEmpty else { return }

            let coords = coffeePins.map(\.coordinate)
            let span = boundingSpanMeters(coords)

            if span.width < 100 && span.height < 100 {
                // GPS-overlap fallback — zoom can't help, open
                // the records sheet for the whole cluster.
                onPresentClusterRecords(coffeePins.map(\.pin.id))
            } else {
                // Spatially separable — animate camera to fit
                // the members with comfortable padding so the
                // markers visibly spread.
                let mapRect = mapRect(for: coords).insetBy(
                    // Slight outward padding so the spread
                    // markers don't end up flush against the
                    // map edges.
                    dx: -span.width * 0.3,
                    dy: -span.height * 0.3
                )
                mapView.setVisibleMapRect(
                    mapRect,
                    edgePadding: UIEdgeInsets(top: 80, left: 40, bottom: 120, right: 40),
                    animated: true
                )
            }
        }

        // MARK: - Imperative trigger handling

        @MainActor
        func applyTriggersIfChanged(
            recenter: Int,
            centerOnUser: Int,
            pins: [GeoMapPin],
            mapView: MKMapView
        ) {
            if recenter != lastRecenterTrigger {
                lastRecenterTrigger = recenter
                if !pins.isEmpty {
                    let region = Self.regionFitting(pins: pins)
                    mapView.setRegion(region, animated: true)
                }
            }
            if centerOnUser != lastCenterOnUserTrigger {
                lastCenterOnUserTrigger = centerOnUser
                let userCoord = mapView.userLocation.coordinate
                if CLLocationCoordinate2DIsValid(userCoord),
                   userCoord.latitude != 0 || userCoord.longitude != 0 {
                    let region = MKCoordinateRegion(
                        center: userCoord,
                        latitudinalMeters: 1_500,
                        longitudinalMeters: 1_500
                    )
                    mapView.setRegion(region, animated: true)
                }
            }
        }

        // MARK: - Geometry helpers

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
            let minLat = lats.min()!
            let maxLat = lats.max()!
            let minLon = lons.min()!
            let maxLon = lons.max()!
            let center = CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLon + maxLon) / 2
            )
            let span = MKCoordinateSpan(
                latitudeDelta: max(maxLat - minLat, 0.05) * 1.4,
                longitudeDelta: max(maxLon - minLon, 0.05) * 1.4
            )
            return MKCoordinateRegion(center: center, span: span)
        }

        /// Bounding `MKMapRect` for an array of coordinates.
        /// Used by `handleClusterTap` to compute zoom-to-fit
        /// camera rect for cluster members.
        private func mapRect(for coords: [CLLocationCoordinate2D]) -> MKMapRect {
            guard let first = coords.first else { return MKMapRect.null }
            var rect = MKMapRect(origin: MKMapPoint(first), size: MKMapSize(width: 0, height: 0))
            for c in coords.dropFirst() {
                let point = MKMapPoint(c)
                let pointRect = MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0))
                rect = rect.union(pointRect)
            }
            return rect
        }

        /// Approximate width/height of a coordinate cloud, in
        /// meters. Used to decide "spread" vs "GPS overlap" in
        /// `handleClusterTap`. Apple recommends going through
        /// `CLLocation.distance(from:)` rather than degrees-to-
        /// meters approximations because it handles latitude
        /// shrinkage near the poles correctly.
        private func boundingSpanMeters(_ coords: [CLLocationCoordinate2D]) -> CGSize {
            guard coords.count >= 2 else { return .zero }
            let lats = coords.map(\.latitude)
            let lons = coords.map(\.longitude)
            let minLat = lats.min()!, maxLat = lats.max()!
            let minLon = lons.min()!, maxLon = lons.max()!
            let avgLat = (minLat + maxLat) / 2

            let height = CLLocation(latitude: minLat, longitude: avgLat)
                .distance(from: CLLocation(latitude: maxLat, longitude: avgLat))
            let width = CLLocation(latitude: avgLat, longitude: minLon)
                .distance(from: CLLocation(latitude: avgLat, longitude: maxLon))
            return CGSize(width: width, height: height)
        }
    }
}

// MARK: - Map style enum

/// Two iOS-Maps-style modes the GeoMap toggle exposes (D-N7 in
/// C60 polish v1). Lives next to `LocationsMapView` because both
/// halves of the binding live there too.
public enum GeoMapStyle: String, CaseIterable, Identifiable, Hashable, Sendable {
    case standard
    case hybrid

    public var id: String { rawValue }

    /// SF Symbol surfaced in the toolbar toggle. `map` for the
    /// flat standard view, `globe.americas.fill` for the hybrid
    /// (satellite + roads) view — same symbols Apple Maps uses.
    public var symbolName: String {
        switch self {
        case .standard: return "map"
        case .hybrid:   return "globe.americas.fill"
        }
    }

    public var localizationKey: String {
        switch self {
        case .standard: return "geoMap.style.standard"
        case .hybrid:   return "geoMap.style.hybrid"
        }
    }
}

// MARK: - Pin annotation view

/// Custom warm pin used for an individual coffee record.
///
/// `MKMarkerAnnotationView` (vs raw `MKAnnotationView`) gives us
/// Apple's standard balloon shape, drop animation, and selection
/// halo for free — we only customise tint + glyph + add a small
/// camera badge subview when the record has photos (E2). After
/// C60 polish v1 the callout is suppressed entirely
/// (`canShowCallout = false`), so tap routing is delegated to
/// the Coordinator's `mapView(_:didSelect:)`.
final class CoffeePinAnnotationView: MKMarkerAnnotationView {

    static let reuseIdentifier: String = "CoffeePinAnnotationView"

    private lazy var cameraBadgeView: UIImageView = {
        let symbol = UIImage(
            systemName: "camera.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        )
        let imageView = UIImageView(image: symbol)
        imageView.tintColor = UIColor(AppPalette.brandPrimary)
        imageView.contentMode = .center
        imageView.frame = CGRect(x: 0, y: 0, width: 16, height: 16)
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
        clusteringIdentifier = CoffeePinAnnotation.clusteringIdentifier
        // CRITICAL for clustering. `MKMarkerAnnotationView`
        // defaults to `displayPriority = .required`, which
        // makes MapKit treat every marker as "must be shown
        // standalone" and silently disables `clusteringIdentifier`.
        // Apple's MapKit "Photo Walks" sample sets `.defaultLow`
        // on cluster-able pins so MapKit can fold overlapping
        // ones together — without this line our pins render
        // individually no matter how close they sit, which is
        // the behaviour we hit before C60 polish v1.1.
        displayPriority = .defaultLow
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

    override func prepareForReuse() {
        super.prepareForReuse()
        cameraBadgeView.isHidden = true
    }

    private func configure() {
        guard let coffeePin = annotation as? CoffeePinAnnotation else { return }

        // C60 polish v1.2: re-apply clustering setup on EVERY
        // annotation bind. `MKMapView` reuses annotation views
        // through a pool; `super.prepareForReuse()` (and possibly
        // private MapKit-internal paths) can reset
        // `displayPriority` back to `.required`, which silently
        // disables `clusteringIdentifier`. Setting these here —
        // not only in `init()` — mirrors Apple's "Photo Walks"
        // MapKit sample, which assigns them in the annotation
        // setter on every bind. Without this, a sub-cluster that
        // panned out of the viewport (or any pin re-rendered by
        // a `setRegion(animated:)` recenter call) loses its
        // clustering identity and shows up as a stand-alone pin
        // with a single record on tap.
        clusteringIdentifier = CoffeePinAnnotation.clusteringIdentifier
        displayPriority = .defaultLow

        // E1: per-drink-type tint. Falls back to brandAccent via
        // `AppPalette.drinkColor(token:)`'s default branch for
        // unknown / custom drink ids.
        markerTintColor = UIColor(AppPalette.drinkColor(token: coffeePin.pin.drinkTypeID))
        glyphImage = UIImage(systemName: "cup.and.saucer.fill")

        animatesWhenAdded = true

        // C60 polish v1: NO CALLOUT. The standard MKMarker
        // balloon is suppressed; tap routes through the
        // Coordinator's `mapView(_:didSelect:)` directly to
        // the records sheet.
        canShowCallout = false

        // C60 polish v1.2: hide MapKit's auto-generated text
        // labels under the marker. Pins have no title/subtitle
        // anyway, but explicit `.hidden` is documented and keeps
        // behaviour identical across iPad / iPhone size classes.
        titleVisibility = .hidden
        subtitleVisibility = .hidden

        // E2: camera badge for pins whose record carries photos.
        cameraBadgeView.isHidden = !coffeePin.pin.hasPhoto
    }
}

// MARK: - Cluster annotation view

/// Cluster view — shown by MapKit when overlapping
/// `CoffeePinAnnotation`s collapse together at the current zoom.
/// Tint policy mirrors E1 for single-drink-type clusters; mixed
/// clusters fall back to the neutral brand colour. Tap is wired
/// in the Coordinator: animated zoom-in by default, fallback to
/// the multi-record sheet when members share GPS coordinates.
///
/// C60 polish v1.3 — **long-press → context menu** with two
/// actions:
/// - **Show N records** — opens the unified records sheet for
///   every member of the cluster (the affordance the user can't
///   reach via tap when members are spread across a continent /
///   country and zoom-in would take many steps).
/// - **Zoom in** — same animated zoom-to-fit as a single tap
///   (kept in the menu for symmetry / discoverability and as a
///   one-handed alternative once the menu is up).
///
/// Tap remains the Apple Maps canon (`single tap = zoom`); the
/// long-press menu is the iOS-native escape hatch for "give me
/// the list right now" without requiring 3–5 sequential zoom
/// taps. `UIContextMenuInteraction` is the same primitive Apple
/// Maps "Mark My Location" uses on annotation views, so the
/// haptic + preview behaviour matches user expectations.
final class CoffeeClusterAnnotationView: MKMarkerAnnotationView, UIContextMenuInteractionDelegate {

    static let reuseIdentifier: String = "CoffeeClusterAnnotationView"

    /// Populated by `Coordinator.mapView(_:viewFor:)` on every
    /// dequeue so the menu's "Show records" action can fire the
    /// same `onPresentClusterRecords` callback the Coordinator
    /// uses for tap-on-GPS-overlap clusters.
    var onShowRecords: (([UUID]) -> Void)?

    /// Populated by `Coordinator.mapView(_:viewFor:)` on every
    /// dequeue. Routes the "Zoom in" action through the same
    /// `handleClusterTap` path the Coordinator uses for a single
    /// tap, so the two affordances stay in sync (separable →
    /// animated zoom; GPS-overlap → records sheet fallback).
    var onZoomIn: ((MKClusterAnnotation) -> Void)?

    override var annotation: MKAnnotation? {
        didSet { configure() }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        // C60 polish v1.3: native long-press context menu. Apple
        // Maps "Mark My Location" pattern — a single
        // `UIContextMenuInteraction` per annotation view, system
        // handles haptic + preview animation, no custom gesture
        // recogniser needed.
        addInteraction(UIContextMenuInteraction(delegate: self))
        configure()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        // Drop stale callbacks captured by the previous bind
        // before MapKit hands the view back through the pool.
        // The Coordinator re-installs fresh closures on the next
        // `viewFor(annotation:)` call.
        onShowRecords = nil
        onZoomIn = nil
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let cluster = annotation as? MKClusterAnnotation else { return nil }
        let coffeePins = cluster.memberAnnotations.compactMap { $0 as? CoffeePinAnnotation }
        guard !coffeePins.isEmpty else { return nil }

        // Snapshot the values we'll need inside the deferred
        // action provider — `self` references in there would
        // race with prepareForReuse if the user dismisses and
        // re-presents the menu while MapKit is reusing views.
        let pinIDs = coffeePins.map(\.pin.id)
        let count = pinIDs.count
        let onShow = onShowRecords
        let onZoom = onZoomIn

        return UIContextMenuConfiguration(
            identifier: nil,
            // No preview — we want the slim two-action menu, not
            // a full annotation-preview sheet (which Apple Maps
            // reserves for POI annotations with rich content).
            previewProvider: nil
        ) { _ in
            let showTitle = String(
                format: NSLocalizedString(
                    "geoMap.cluster.menu.showRecords %lld",
                    comment: "Cluster long-press menu — list all member records"
                ),
                count
            )
            let showAction = UIAction(
                title: showTitle,
                image: UIImage(systemName: "list.bullet")
            ) { _ in
                onShow?(pinIDs)
            }
            let zoomAction = UIAction(
                title: NSLocalizedString(
                    "geoMap.cluster.menu.zoomIn",
                    comment: "Cluster long-press menu — animated zoom-in"
                ),
                image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")
            ) { _ in
                onZoom?(cluster)
            }
            return UIMenu(title: "", children: [showAction, zoomAction])
        }
    }

    private func configure() {
        guard let cluster = annotation as? MKClusterAnnotation else { return }

        let coffeePins = cluster.memberAnnotations.compactMap { $0 as? CoffeePinAnnotation }
        let drinkTypeIDs = Set(coffeePins.map(\.pin.drinkTypeID))

        if drinkTypeIDs.count == 1, let single = drinkTypeIDs.first {
            markerTintColor = UIColor(AppPalette.drinkColor(token: single))
        } else {
            markerTintColor = UIColor(AppPalette.brandPrimary)
        }

        glyphImage = UIImage(systemName: "cup.and.saucer.fill")

        // Counterpart to the pin's `.defaultLow` — clusters must
        // always be visible. Apple's MapKit clustering sample sets
        // `.required` on the cluster view so MapKit never drops
        // it in favour of a competing standalone pin.
        displayPriority = .required

        animatesWhenAdded = true
        canShowCallout = false

        // C60 polish v1.2: suppress MapKit's auto-generated
        // "<count>" title and "+N more" subtitle text labels
        // under the cluster bubble. The count is already drawn
        // by `MKMarkerAnnotationView` as a badge on top of the
        // bubble itself, so the under-marker labels are pure
        // duplication / noise. The user explicitly asked for
        // "without subtitles" and called out the "+5 more"
        // string as confusing.
        titleVisibility = .hidden
        subtitleVisibility = .hidden
    }
}

// MARK: - Long-press preview annotation (C65c — E3)

/// Single transient marker dropped at the user's long-press
/// location while the "Add coffee here?" confirmation sheet is
/// up. Lives under its own annotation class so the Coordinator's
/// `mapView(_:viewFor:)` can route it to a distinct view (and so
/// `didSelect` can early-return without firing any of the
/// CoffeePin / cluster paths).
///
/// **Not clusterable** — no `clusteringIdentifier` is set on the
/// annotation view, so MapKit never folds the preview into an
/// existing cluster even if it lands right on top of one.
final class LongPressPreviewAnnotation: NSObject, MKAnnotation {
    /// Direct stored `coordinate` (vs computed) so MapKit-internal
    /// KVO observers fire correctly when the annotation is added.
    /// Marked dynamic so `MKAnnotation`'s default subscription
    /// path picks up the value at insert time.
    @objc dynamic var coordinate: CLLocationCoordinate2D

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
        super.init()
    }
}

/// Annotation view for `LongPressPreviewAnnotation`. Brand-tinted
/// marker with a `plus` glyph so the affordance reads as "tap to
/// confirm Add coffee" without needing a label. Higher
/// `displayPriority` than regular pins so MapKit doesn't elide
/// the preview if it lands close to other markers; not part of
/// any cluster identifier so it never folds.
final class LongPressPreviewAnnotationView: MKMarkerAnnotationView {
    static let reuseIdentifier: String = "LongPressPreviewAnnotationView"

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
        // Brand colour matches the floating Add CTA (C65b) and
        // the GeoStats pill so the user reads "this preview
        // belongs to the Add-coffee flow" instantly.
        markerTintColor = UIColor(AppPalette.brandPrimary)
        glyphImage = UIImage(systemName: "plus")
        animatesWhenAdded = true
        canShowCallout = false
        // Higher than CoffeePin's .defaultLow so a near-overlap
        // never elides the preview; not .required because we want
        // the user to still see the regular pins around it.
        displayPriority = .defaultHigh
        titleVisibility = .hidden
        subtitleVisibility = .hidden
        // Explicitly opt out of clustering. `nil` is the default
        // but stating it here documents intent.
        clusteringIdentifier = nil
    }
}

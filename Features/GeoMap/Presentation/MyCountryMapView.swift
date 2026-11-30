import SwiftUI
import MapKit

/// "My country" renderer for the GeoMap tab (C117).
///
/// - The home country stays bright; everything else sits under one
///   "world minus the country" mask polygon tinted with the app
///   background, so the rest of the map reads as faded paper.
/// - The camera opens on the country (`MyCountryMapLayout.focusRect`),
///   cannot zoom out much further and cannot pan away
///   (`cameraBoundary`).
/// - Each city is a brand circle sized by cups. Cities that collide on
///   screen fold into a native `MKClusterAnnotation` named after the
///   biggest one ("Тбилиси +2"); tapping it zooms in. Cities sit at least
///   `GeoMapCityAggregate.mergeRadiusMeters` apart, so zoom always splits
///   a cluster.
///
/// UIKit bridge for the same reason as `LocationsMapView`: SwiftUI `Map`
/// has no clustering. The parent keys this view by country code, so a
/// new home country remounts it and the one-shot camera setup reruns.
struct MyCountryMapView: UIViewRepresentable {

    let geometry: CountryGeometry?
    /// Camera anchor when the country has neither a polygon nor cities.
    let fallbackCenter: Location.Coordinates?
    let cities: [GeoMapCity]
    let recenterTrigger: Int
    let onCityTap: (String) -> Void

    func makeUIView(context: Context) -> LayoutAwareMapView {
        let mapView = LayoutAwareMapView()
        mapView.delegate = context.coordinator
        mapView.isPitchEnabled = false
        mapView.isRotateEnabled = false
        mapView.showsUserLocation = false
        mapView.showsBuildings = false

        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        mapView.preferredConfiguration = configuration

        mapView.register(
            CityBubbleAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: CityBubbleAnnotationView.reuseIdentifier
        )
        mapView.register(
            CityClusterAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: CityClusterAnnotationView.reuseIdentifier
        )

        let coordinator = context.coordinator
        coordinator.geometry = geometry
        coordinator.fallbackCenter = fallbackCenter
        coordinator.lastRecenterTrigger = recenterTrigger
        coordinator.installCountryOverlays(on: mapView)
        // The camera needs real bounds to turn the opening rect into a
        // zoom limit, and `makeUIView` runs at zero size.
        mapView.onFirstLayout = { [weak coordinator] mapView in
            coordinator?.applyCamera(on: mapView, initial: true)
        }
        return mapView
    }

    func updateUIView(_ mapView: LayoutAwareMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onCityTap = onCityTap
        coordinator.sync(cities: cities, mapView: mapView)
        if recenterTrigger != coordinator.lastRecenterTrigger {
            coordinator.lastRecenterTrigger = recenterTrigger
            coordinator.applyCamera(on: mapView, initial: false)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {

        var onCityTap: (String) -> Void = { _ in }
        var geometry: CountryGeometry?
        var fallbackCenter: Location.Coordinates?
        var lastRecenterTrigger = 0

        private var annotationsByID: [String: CityAnnotation] = [:]

        private static let cameraPadding = UIEdgeInsets(top: 110, left: 36, bottom: 170, right: 36)

        func installCountryOverlays(on mapView: MKMapView) {
            guard let rings = geometry?.polygons.filter({ $0.count >= 3 }), !rings.isEmpty else { return }

            let holes = rings.map { ring in
                MKPolygon(coordinates: ring.map(\.clCoordinate), count: ring.count)
            }
            let world = MKMapRect.world
            let corners = [
                MKMapPoint(x: world.minX, y: world.minY),
                MKMapPoint(x: world.maxX, y: world.minY),
                MKMapPoint(x: world.maxX, y: world.maxY),
                MKMapPoint(x: world.minX, y: world.maxY)
            ]
            let mask = MKPolygon(points: corners, count: corners.count, interiorPolygons: holes)
            mapView.addOverlay(mask, level: .aboveLabels)

            let outlines = rings.map { ring in
                let closed = (ring + [ring[0]]).map(\.clCoordinate)
                return MKPolyline(coordinates: closed, count: closed.count)
            }
            mapView.addOverlays(outlines, level: .aboveLabels)
        }

        func applyCamera(on mapView: MKMapView, initial: Bool) {
            guard let focus = MyCountryMapLayout.focusRect(
                countryRings: geometry?.polygons ?? [],
                cities: annotationsByID.values.map(\.city.coordinates),
                fallbackCenter: fallbackCenter
            ) else { return }

            guard initial else {
                mapView.setVisibleMapRect(focus, edgePadding: Self.cameraPadding, animated: true)
                return
            }
            mapView.setVisibleMapRect(focus, edgePadding: Self.cameraPadding, animated: false)
            let distance = mapView.camera.centerCoordinateDistance
            if distance > 0 {
                mapView.setCameraZoomRange(
                    MKMapView.CameraZoomRange(
                        maxCenterCoordinateDistance: distance * MyCountryMapLayout.maxZoomOutFactor
                    ),
                    animated: false
                )
            }
            mapView.setCameraBoundary(
                MKMapView.CameraBoundary(mapRect: MyCountryMapLayout.boundaryRect(around: focus)),
                animated: false
            )
        }

        /// Reconciles annotations with `cities` by id; a city whose cups,
        /// name or centre changed is replaced so its view redraws.
        func sync(cities: [GeoMapCity], mapView: MKMapView) {
            let incoming = Dictionary(uniqueKeysWithValues: cities.map { ($0.id, $0) })

            var added: [CityAnnotation] = []
            var removed: [CityAnnotation] = []
            for city in cities {
                if let existing = annotationsByID[city.id] {
                    guard existing.city != city else { continue }
                    removed.append(existing)
                }
                let annotation = CityAnnotation(city: city)
                annotationsByID[city.id] = annotation
                added.append(annotation)
            }
            for (id, annotation) in annotationsByID where incoming[id] == nil {
                annotationsByID.removeValue(forKey: id)
                removed.append(annotation)
            }
            if !removed.isEmpty { mapView.removeAnnotations(removed) }
            if !added.isEmpty { mapView.addAnnotations(added) }
        }

        // MARK: MKMapViewDelegate

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polygon = overlay as? MKPolygon {
                let renderer = MKPolygonRenderer(polygon: polygon)
                renderer.fillColor = UIColor(AppPalette.background).withAlphaComponent(0.72)
                renderer.strokeColor = nil
                return renderer
            }
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = UIColor(AppPalette.brandPrimary).withAlphaComponent(0.55)
                renderer.lineWidth = 1.5
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let cluster = annotation as? MKClusterAnnotation {
                return mapView.dequeueReusableAnnotationView(
                    withIdentifier: CityClusterAnnotationView.reuseIdentifier,
                    for: cluster
                )
            }
            if let city = annotation as? CityAnnotation {
                return mapView.dequeueReusableAnnotationView(
                    withIdentifier: CityBubbleAnnotationView.reuseIdentifier,
                    for: city
                )
            }
            return nil
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
            mapView.deselectAnnotation(annotation, animated: false)

            if let city = annotation as? CityAnnotation {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onCityTap(city.city.id)
                return
            }
            if let cluster = annotation as? MKClusterAnnotation {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                zoom(into: cluster, on: mapView)
            }
        }

        private func zoom(into cluster: MKClusterAnnotation, on mapView: MKMapView) {
            let rect = cluster.memberAnnotations.reduce(MKMapRect.null) { rect, member in
                rect.union(MKMapRect(origin: MKMapPoint(member.coordinate), size: MKMapSize(width: 0, height: 0)))
            }
            guard !rect.isNull else { return }
            mapView.setVisibleMapRect(
                rect.insetBy(dx: -rect.width * 0.3, dy: -rect.height * 0.3),
                edgePadding: Self.cameraPadding,
                animated: true
            )
        }
    }
}

// MARK: - Map view

/// `MKMapView` that reports its first non-zero layout, the earliest
/// moment `setVisibleMapRect` produces a meaningful camera distance.
final class LayoutAwareMapView: MKMapView {

    var onFirstLayout: ((MKMapView) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, let callback = onFirstLayout else { return }
        onFirstLayout = nil
        callback(self)
    }
}

// MARK: - Annotations

final class CityAnnotation: NSObject, MKAnnotation {

    static let clusteringIdentifier = "geoMap.myCountry.city"

    let city: GeoMapCity
    @objc dynamic var coordinate: CLLocationCoordinate2D

    init(city: GeoMapCity) {
        self.city = city
        self.coordinate = city.coordinates.clCoordinate
        super.init()
    }
}

/// One city: brand circle with the cup count, name underneath.
final class CityBubbleAnnotationView: MKAnnotationView {

    static let reuseIdentifier = "CityBubbleAnnotationView"

    private let bubble = CityBubbleView()

    override var annotation: MKAnnotation? {
        didSet { configure() }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        collisionMode = .circle
        addSubview(bubble)
        configure()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    private func configure() {
        guard let city = (annotation as? CityAnnotation)?.city else { return }
        // Re-applied on every bind: reuse can reset both, and a
        // `.required` priority silently disables clustering.
        clusteringIdentifier = CityAnnotation.clusteringIdentifier
        displayPriority = MKFeatureDisplayPriority(rawValue: Float(min(300 + city.cupsCount, 900)))

        let diameter = CGFloat(MyCountryMapLayout.bubbleDiameter(cups: city.cupsCount))
        bubble.configure(diameter: diameter, count: city.cupsCount, caption: city.name)
        frame = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        bubble.frame = bounds

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = String(
            format: NSLocalizedString("geoMap.myCountry.city.a11y %@ %lld", comment: "City circle"),
            city.name, city.cupsCount
        )
    }
}

/// Several cities that collide on screen: one circle for all their cups,
/// named after the biggest city.
final class CityClusterAnnotationView: MKAnnotationView {

    static let reuseIdentifier = "CityClusterAnnotationView"

    private let bubble = CityBubbleView()

    override var annotation: MKAnnotation? {
        didSet { configure() }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        collisionMode = .circle
        addSubview(bubble)
        configure()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    private func configure() {
        guard let cluster = annotation as? MKClusterAnnotation else { return }
        displayPriority = .required

        let cities = cluster.memberAnnotations.compactMap { ($0 as? CityAnnotation)?.city }
        guard let lead = MyCountryMapLayout.leadingCity(cities) else { return }
        let cups = cities.reduce(0) { $0 + $1.cupsCount }
        let caption = String(
            format: NSLocalizedString("geoMap.myCountry.cluster.caption %@ %lld", comment: "Cluster caption"),
            lead.name, cities.count - 1
        )

        let diameter = CGFloat(MyCountryMapLayout.bubbleDiameter(cups: cups))
        bubble.configure(diameter: diameter, count: cups, caption: caption)
        frame = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        bubble.frame = bounds

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = String(
            format: NSLocalizedString("geoMap.myCountry.city.a11y %@ %lld", comment: "City circle"),
            caption, cups
        )
        accessibilityHint = NSLocalizedString("geoMap.myCountry.cluster.a11y.hint", comment: "Cluster hint")
    }
}

/// Circle + count + caption below. The caption hangs outside the bounds
/// so the annotation's centre stays on the city and collisions use the
/// circle only.
final class CityBubbleView: UIView {

    private let circle = UIView()
    private let countLabel = UILabel()
    private let captionLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        isUserInteractionEnabled = false

        circle.backgroundColor = UIColor(AppPalette.brandPrimary)
        circle.layer.borderColor = UIColor(AppPalette.background).cgColor
        circle.layer.borderWidth = 2
        circle.layer.shadowColor = UIColor.black.cgColor
        circle.layer.shadowOpacity = 0.18
        circle.layer.shadowRadius = 4
        circle.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(circle)

        countLabel.textColor = UIColor(AppPalette.textOnBrand)
        countLabel.textAlignment = .center
        countLabel.adjustsFontSizeToFitWidth = true
        countLabel.minimumScaleFactor = 0.6
        circle.addSubview(countLabel)

        captionLabel.font = Self.roundedFont(size: 12, weight: .semibold)
        captionLabel.textColor = .label
        captionLabel.textAlignment = .center
        captionLabel.layer.shadowColor = UIColor(AppPalette.background).cgColor
        captionLabel.layer.shadowOpacity = 1
        captionLabel.layer.shadowRadius = 2
        captionLabel.layer.shadowOffset = .zero
        addSubview(captionLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    func configure(diameter: CGFloat, count: Int, caption: String) {
        circle.frame = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        circle.layer.cornerRadius = diameter / 2

        countLabel.font = Self.roundedFont(size: max(13, diameter * 0.36), weight: .bold, monospacedDigits: true)
        countLabel.text = count.formatted()
        countLabel.frame = circle.bounds.insetBy(dx: 4, dy: 4)

        captionLabel.text = caption
        let size = captionLabel.sizeThatFits(CGSize(width: 160, height: 40))
        let width = min(size.width, 160)
        captionLabel.frame = CGRect(
            x: (diameter - width) / 2,
            y: diameter + 3,
            width: width,
            height: size.height
        )
    }

    private static func roundedFont(size: CGFloat, weight: UIFont.Weight, monospacedDigits: Bool = false) -> UIFont {
        var font = monospacedDigits
            ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            : UIFont.systemFont(ofSize: size, weight: weight)
        if let rounded = font.fontDescriptor.withDesign(.rounded) {
            font = UIFont(descriptor: rounded, size: size)
        }
        return font
    }
}

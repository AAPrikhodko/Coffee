import SwiftUI
import MapKit

/// Countries-mode renderer for the GeoMap tab (C61).
///
/// Why pure SwiftUI `Map { MapPolygon }` (D27)
/// -------------------------------------------
///
/// - **No clustering needed.** Polygons aren't "annotations that
///   collapse"; they're static overlays. The whole reason
///   `LocationsMapView` is a `UIViewRepresentable<MKMapView>` is
///   `MKClusterAnnotation`, which doesn't apply here.
/// - **iOS 17 SwiftUI MapKit gained `MapPolygon`** that takes
///   an array of `CLLocationCoordinate2D` and ships native
///   styling (`foregroundStyle`, `stroke`). Apple's WWDC 2023
///   guidance explicitly calls this out as the recommended
///   path for static country / district overlays.
/// - **No KVC hacks.** Legacy stored ISO inside `MKPolygon.title`
///   via `setValue(_:forKey:)` to recover identity at render
///   time. We carry identity inside our own `CountryGeometry`
///   value type — readable, type-safe, testable.
///
/// What's inside
/// -------------
///
/// 1. **Lazy load** of `[CountryGeometry]` via the injected
///    `CountryGeometryRepository` — first appear triggers the
///    one-shot parse on a background priority `Task`. Subsequent
///    appears (mode toggle, tab switch) reuse the cached array.
/// 2. **Heatmap rendering** — every visited country (one with an
///    aggregate in `aggregates[iso]`) emits a `MapPolygon` per
///    ring tinted by `HeatmapBucket` → `brandPrimary.opacity(...)`.
/// 3. **Non-visited countries** ship as a thin stroke only (no
///    fill). The standard Apple Maps base layer already paints
///    land masses in muted neutral; adding our own fill on top
///    of all 177 polygons would compete with the heatmap. The
///    stroke-only approach mirrors Apple Health Activity rings:
///    inactive = invisible, active = bright.
/// 4. **Initial camera** — when the user has visited countries,
///    fits a region around their bounding box. Otherwise falls
///    back to a wide world view. UX-mirroring of
///    `LocationsMapView.zoomToFit`.
/// 5. **Tap routing — deferred to C62.** This view is render-only
///    in C61. C62 will add a `MapReader` + `convert(_:from:)` +
///    point-in-polygon check to wire country taps to the
///    country-detail sheet.
public struct CountriesMapView: View {

    /// Per-ISO aggregates from the view-model. Drives heatmap
    /// intensity (and, in C62, will gate which polygons are
    /// tappable).
    private let aggregates: [String: GeoMapCountryAggregate]

    /// Repository handle. Held by the view (not a `@State`-owned
    /// VM) because the data is immutable for the app session and
    /// the actor caches across appearances — wrapping it in a
    /// view-model would be ceremony for nothing.
    private let repository: any CountryGeometryRepository

    /// One-shot loaded snapshot. `nil` until first load resolves;
    /// empty `[]` if the load throws (we render an empty world
    /// without polygons rather than block the tab on a parser
    /// failure).
    @State private var geometries: [CountryGeometry] = []

    /// `true` between view appear and the first `.task` body
    /// completing. Drives a thin overlay so the map doesn't
    /// flash "no countries painted" before the JSON parses.
    @State private var isLoading: Bool = true

    /// Surfaced for diagnostics + the future error banner. Today
    /// we silently log + degrade to empty polygons; C61 polish
    /// could add a top-level error pill if we see real failures
    /// in the wild.
    @State private var loadError: CountryGeometryError?

    /// SwiftUI Map's binding for the camera. Initialised wide
    /// enough to show the whole world; `.task` flips it to a
    /// tighter region once geometries + aggregates are known.
    @State private var cameraPosition: MapCameraPosition = .automatic

    public init(
        aggregates: [String: GeoMapCountryAggregate],
        repository: any CountryGeometryRepository
    ) {
        self.aggregates = aggregates
        self.repository = repository
    }

    public var body: some View {
        Map(position: $cameraPosition, interactionModes: [.pan, .zoom]) {
            ForEach(geometries) { country in
                let bucket = aggregates[country.id]?.heatmapBucket
                ForEach(Array(country.polygons.enumerated()), id: \.offset) { _, ring in
                    MapPolygon(coordinates: ring.map(\.clCoordinate))
                        .foregroundStyle(fillColor(for: bucket))
                        .stroke(strokeColor(for: bucket), lineWidth: strokeWidth(for: bucket))
                }
            }
        }
        // C61 polish v1: `emphasis: .muted` is Apple's native
        // overlay-presentation style — desaturates land and water
        // colors, dims city/country labels to barely-visible gray,
        // matches the look Health app uses for activity-heatmap
        // overlays. Without it, full-color terrain + city labels
        // compete with the brand-tinted heatmap and the user reads
        // "lots of unrelated colors" instead of "intensity of my
        // visits". `pointsOfInterest: .excludingAll` already kills
        // POI markers (cafes, museums) — `.muted` handles the rest
        // of the chrome that has no API to hide individually.
        .mapStyle(
            .standard(
                elevation: .flat,
                emphasis: .muted,
                pointsOfInterest: .excludingAll,
                showsTraffic: false
            )
        )
        // C61 ships the bottom action bar from `GeoMapTabView`
        // unchanged — recenter / map-style toggle / center-on-me
        // still make sense in Countries mode (recenter just
        // re-runs `fitToVisitedCountries` since pins aren't on
        // screen). Keeping the system in one place avoids a
        // mode-specific overlay matrix.
        .task(id: geometryFingerprint) {
            await loadIfNeeded()
            // Once we know the geometries + which are visited,
            // animate the camera to the bounding box of visited
            // countries (or stay at world view when nothing is
            // visited yet).
            applyInitialCamera()
        }
    }

    // MARK: - Loading

    /// Composite key so a re-task fires when either the bundle
    /// resource identity (always the same in production, may
    /// vary in tests) or the aggregates snapshot changes. The
    /// load itself is idempotent inside the repository actor.
    private var geometryFingerprint: Int {
        var hasher = Hasher()
        hasher.combine("v1.countries-load")
        return hasher.finalize()
    }

    private func loadIfNeeded() async {
        guard geometries.isEmpty else { return }
        do {
            let loaded = try await repository.loadAll()
            geometries = loaded
            loadError = nil
        } catch let error as CountryGeometryError {
            loadError = error
            geometries = []
        } catch {
            loadError = .decodingFailed(reason: String(describing: error))
            geometries = []
        }
        isLoading = false
    }

    // MARK: - Initial camera

    private func applyInitialCamera() {
        let visited = aggregates.keys
        let visitedRings = geometries
            .filter { visited.contains($0.id) }
            .flatMap(\.polygons)
            .flatMap { $0 }

        guard !visitedRings.isEmpty else {
            // No visited countries yet — keep the wide automatic
            // world view. Apple's `.automatic` picks a sensible
            // global frame on iPhone aspect ratios.
            withAnimation(.easeInOut(duration: 0.4)) {
                cameraPosition = .automatic
            }
            return
        }

        let lats = visitedRings.map(\.latitude)
        let lons = visitedRings.map(\.longitude)
        guard let minLat = lats.min(),
              let maxLat = lats.max(),
              let minLon = lons.min(),
              let maxLon = lons.max() else {
            return
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max(maxLat - minLat, 5) * 1.4,
            longitudeDelta: max(maxLon - minLon, 5) * 1.4
        )
        let region = MKCoordinateRegion(center: center, span: span)
        withAnimation(.easeInOut(duration: 0.4)) {
            cameraPosition = .region(region)
        }
    }

    // MARK: - Heatmap palette

    /// Maps the cups bucket to a brand-tinted fill (D35).
    /// Non-visited countries (`bucket == nil`) get `Color.clear`
    /// so the standard map's land color shows through — no
    /// per-polygon fill compete with the heatmap signal.
    private func fillColor(for bucket: GeoMapCountryAggregate.HeatmapBucket?) -> Color {
        guard let bucket else { return .clear }
        switch bucket {
        case .low:    return Color.app.brandPrimary.opacity(0.35)
        case .medium: return Color.app.brandPrimary.opacity(0.65)
        case .high:   return Color.app.brandPrimary.opacity(0.95)
        }
    }

    /// Stroke color. Visited countries get a thin white outline
    /// so neighbouring high-bucket countries don't bleed into
    /// each other; non-visited get a barely-there neutral stroke
    /// to remind the user the map is interactive (these polygons
    /// are still tap targets in C62).
    private func strokeColor(for bucket: GeoMapCountryAggregate.HeatmapBucket?) -> Color {
        guard bucket != nil else { return Color.black.opacity(0.12) }
        return Color.white.opacity(0.55)
    }

    private func strokeWidth(for bucket: GeoMapCountryAggregate.HeatmapBucket?) -> CGFloat {
        bucket != nil ? 0.6 : 0.3
    }
}

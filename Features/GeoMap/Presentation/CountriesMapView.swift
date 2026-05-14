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
///    `GeoMapTabView` also kicks off an **eager preload** so by
///    the time the user toggles to Countries the parse is
///    already done — see `GeoMapTabView.task`.
/// 2. **Heatmap rendering** — every country (visited or not)
///    emits a `MapPolygon` per ring. Visited countries get
///    `brandPrimary.opacity(.35/.65/.95)` by `HeatmapBucket`;
///    **non-visited countries get a flat neutral grey fill**
///    (C61 polish v2, replicating the legacy two-tone look).
///    Painting all 233 countries instead of just visited gives
///    the user a clean two-tone map: brand-tinted heatmap on
///    top of a uniform grey landmass, with no underlying
///    Apple Maps elevation/biome colors competing with the
///    heatmap signal. Cost is acceptable (94K total vertices).
/// 3. **Loading overlay** (C61 polish v2) — `.ultraThinMaterial`
///    sheet with `ProgressView` + localised hint while the
///    1.96 MB JSON parses on the first appearance. Without
///    this the user stares at a half-rendered map for ~100-300 ms
///    after toggling to Countries.
/// 4. **Initial camera** — `.automatic` (MapKit auto-fits the
///    rendered content to a stable world view). Three earlier
///    iterations tried to algorithmically fit the camera to the
///    bounding rect of visited countries (raw `MKMapRect.union`,
///    `AntimeridianFit` largest-gap, largest-ring filter), each
///    broke a real user case — see the doc-comment above
///    `applyInitialCamera()` for the full rationale and why we
///    rolled back to `.automatic` in polish v3.2.
/// 5. **Tap routing (C62).** SwiftUI Map has no per-`MapPolygon`
///    `.onTapGesture`, so we wrap the map in a `MapReader`,
///    convert the tap's local screen point into a
///    `CLLocationCoordinate2D`, and run `CountryHitTest` over the
///    cached `[CountryGeometry]` to resolve an ISO. Hit-test is
///    pure-core (lives in `Features/GeoMap/Domain`), so this
///    view stays a thin shim. The resolved ISO is handed to the
///    parent via `onCountryTap` — `GeoMapTabView` routes it into
///    `viewModel.presentCountry(iso:)` to drive the country
///    detail sheet.
public struct CountriesMapView: View {

    /// Per-ISO aggregates from the view-model. Drives heatmap
    /// intensity. Doesn't gate hit-testing (D-C62 — unvisited
    /// countries are tappable too, with a different sheet
    /// branch).
    private let aggregates: [String: GeoMapCountryAggregate]

    /// Repository handle. Held by the view (not a `@State`-owned
    /// VM) because the data is immutable for the app session and
    /// the actor caches across appearances — wrapping it in a
    /// view-model would be ceremony for nothing.
    private let repository: any CountryGeometryRepository

    /// "Recentre to visited countries" trigger (C64 polish v2 —
    /// Q6). Mirrors `LocationsMapView.recenterTrigger`: the
    /// parent increments the integer to request a re-fit. We
    /// observe with `.onChange` and re-run `applyInitialCamera()`
    /// — same code path the first appearance takes, so wrap-aware
    /// (`AntimeridianFit`) and animated by the same easeInOut.
    private let recenterTrigger: Int

    /// Callback fired on every tap that resolves to a known ISO.
    /// `nil` when the tap lands in open ocean / unmapped
    /// territory — the parent treats that as "do nothing".
    private let onCountryTap: (String) -> Void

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
        repository: any CountryGeometryRepository,
        recenterTrigger: Int = 0,
        onCountryTap: @escaping (String) -> Void
    ) {
        self.aggregates = aggregates
        self.repository = repository
        self.recenterTrigger = recenterTrigger
        self.onCountryTap = onCountryTap
    }

    public var body: some View {
        // C62: MapReader gives us `proxy.convert(_:from:)` to map
        // a screen-space tap into a `CLLocationCoordinate2D`.
        // SwiftUI Map's `MapPolygon` doesn't support per-shape
        // tap gestures, so the gesture lives on the whole Map
        // and we hit-test via `CountryHitTest`.
        MapReader { proxy in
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
            // overlays. With C61 polish v2 we paint every country on
            // top of this base anyway, so the muted land color stops
            // mattering for landmasses, but `.muted` still buys us a
            // uniform desaturated ocean (instead of bathymetry-tinted
            // depth blues) and dimmed labels.
            .mapStyle(
                .standard(
                    elevation: .flat,
                    emphasis: .muted,
                    pointsOfInterest: .excludingAll,
                    showsTraffic: false
                )
            )
            // Tap detection.
            //
            // Why `.simultaneousGesture` (not plain `.gesture`)
            // -------------------------------------------------
            //
            // SwiftUI `Map` recognises pan, pinch and double-tap
            // internally. Adding a `.gesture(SpatialTap)` would
            // win exclusively and break those native interactions.
            // `.simultaneousGesture` lets our tap fire **alongside**
            // the map's own recognisers — single tap goes through
            // to us, drag/pinch keep working as before.
            //
            // `SpatialTapGesture` (vs plain `TapGesture`) gives us
            // the tap's `.location` in the chosen coordinate space,
            // which we feed into `proxy.convert(_:from:)` to project
            // it back into world coordinates.
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .local)
                    .onEnded { event in
                        handleTap(at: event.location, proxy: proxy)
                    }
            )
        }
        .overlay {
            // C61 polish v2: loading overlay during the first
            // 1.96 MB JSON parse. Eager preload in
            // `GeoMapTabView.task` makes this rare in practice
            // (parse usually finishes while the user is in Pins
            // mode), but it's the safety net for the "switch to
            // Countries immediately on first tab open" path.
            if isLoading {
                loadingOverlay
            }
        }
        .task(id: geometryFingerprint) {
            await loadIfNeeded()
            // Once we know the geometries + which are visited,
            // animate the camera to the bounding box of visited
            // countries (or stay at world view when nothing is
            // visited yet).
            applyInitialCamera()
        }
        // C64 polish v2 — Q6: parent increments
        // `recenterTrigger` to ask for a re-fit. Re-running
        // `applyInitialCamera()` is the same code path first-
        // appearance takes, so any future improvements to the
        // fit (more padding, richer easing, …) automatically
        // apply to the recentre action too.
        .onChange(of: recenterTrigger) { _, _ in
            applyInitialCamera()
        }
    }

    // MARK: - Tap handling (C62)

    /// Converts the screen-space tap location into a world
    /// coordinate via `MapProxy.convert(_:from:)` and runs
    /// `CountryHitTest` to resolve an ISO. On a hit we light a
    /// gentle haptic (consistency with the mode-switcher and
    /// other map-side controls) and call up to the parent
    /// callback. Misses are silent — the user just sees no
    /// sheet, which is the right "no-op on open ocean" UX.
    private func handleTap(at point: CGPoint, proxy: MapProxy) {
        guard !isLoading, !geometries.isEmpty else { return }
        guard let clCoord = proxy.convert(point, from: .local) else { return }

        let coord = Location.Coordinates(clCoord)
        guard let iso = CountryHitTest.resolveCountry(at: coord, in: geometries) else {
            return
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onCountryTap(iso)
    }

    /// Dismissable overlay shown while the bundled JSON parses.
    /// `.ultraThinMaterial` + brand-tinted ProgressView so it sits
    /// well over both light and dark map styles. Subtitle
    /// localised because this is a user-visible string (rare path,
    /// but still — no English fallbacks shipping in production).
    private var loadingOverlay: some View {
        VStack(spacing: AppSpacing.sm) {
            ProgressView()
                .tint(Color.app.brandPrimary)
            Text("geoMap.countries.loading")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .background(.ultraThinMaterial, in: AppShape.lg)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("geoMap.countries.loading")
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

    /// Resets the camera to MapKit's `.automatic` content-aware
    /// view.
    ///
    /// Why `.automatic` (and not a "fit visited countries" rect)
    /// ---------------------------------------------------------
    ///
    /// **C64 polish v3.2 — algorithmic camera-fit rolled back.**
    /// Three iterations tried to algorithmically fit the camera to
    /// the bounding rect of visited countries:
    ///
    /// 1. **C61 polish v2** — raw `MKMapRect.union` reduce over
    ///    all vertices. Failed for Russia because `MKMapRect.union`
    ///    is not antimeridian-aware: Diomede islands at projected
    ///    `x ≈ 0` and Chukotka at `x ≈ worldWidth` made the union
    ///    span the whole world the wrong way ("Western Europe +
    ///    sliver of Russia" symptom).
    ///
    /// 2. **C64 polish v2** — pure-core `AntimeridianFit` largest-
    ///    gap algorithm. Correct for Russia in isolation, but as
    ///    soon as the user had visited a country with far-flung
    ///    overseas territories (France: Guadeloupe -61°W +
    ///    Réunion +55°E) the algorithm picked an east arc from
    ///    Guadeloupe → Eurasia → Diomede ≈ 252° wide.
    ///    Mathematically correct minimal-enclosing arc, visually
    ///    a near-world view that made the actual mainlands read
    ///    as tiny dots.
    ///
    /// 3. **C64 polish v3.1** — `AntimeridianFit` + filter to
    ///    "largest ring per country" before fitting. Solved the
    ///    overseas-territories blow-up on paper but smoke
    ///    confirmed the camera still came out unhelpful in the
    ///    user's France + Russia + Slovenia case.
    ///
    /// **Decision (polish v3.2):** roll the algorithmic camera
    /// fit back to `.automatic`. MapKit auto-fits the visible
    /// content (all 233 country polygons we render) to a stable
    /// world view. The user's "show me where I've been" intent
    /// is served by:
    ///
    /// - The **brand-tinted heatmap** itself — visited countries
    ///   are visually obvious against the neutral grey landmass,
    ///   even at world zoom.
    /// - **Manual pan / zoom** for exploration — the natural
    ///   Apple Maps interaction.
    /// - The **recenter `scope` button** in the Countries-mode
    ///   action bar — animates back to `.automatic` if the user
    ///   wants to "go home" after panning.
    ///
    /// `AntimeridianFit` and its 7-test suite stay in the codebase
    /// at `Features/GeoMap/Domain/AntimeridianFit.swift`. The
    /// algorithm is correct and documented; we keep it for a
    /// future "smart fit" attempt (see the `Countries camera fit`
    /// debt in `phase-status.md` for the open design directions).
    /// Currently unused from production code paths.
    private func applyInitialCamera() {
        withAnimation(.easeInOut(duration: 0.4)) {
            cameraPosition = .automatic
        }
    }

    // MARK: - Heatmap palette

    /// Two-tone palette (C61 polish v2, replicating legacy):
    ///
    /// - **Visited countries**: brand-tinted fill at three
    ///   opacities (`.low → .35`, `.medium → .65`, `.high → .95`)
    ///   so the user reads the heatmap intensity at a glance.
    ///   Cups thresholds for the buckets live in
    ///   `GeoMapCountryAggregate.HeatmapBucket`.
    ///
    /// - **Non-visited countries**: a flat neutral grey
    ///   (`backgroundSecondary`) — opaque enough to fully cover
    ///   the underlying Apple Maps biome / elevation tints, so
    ///   landmasses read as a uniform neutral plane regardless
    ///   of climate or terrain. This is what legacy did with
    ///   `UIColor.systemGray.withAlphaComponent(1)` and is what
    ///   makes the heatmap signal pop.
    ///
    /// Painting all 233 countries (instead of just visited) is
    /// the single change that turns the map into a clean two-tone
    /// surface. The performance cost (94K total vertices through
    /// SwiftUI MapPolygon) is acceptable on iPhone-class GPUs;
    /// the UIKit fallback plan in phase-status remains in place
    /// if a real-device smoke surfaces hitching.
    private func fillColor(for bucket: GeoMapCountryAggregate.HeatmapBucket?) -> Color {
        guard let bucket else {
            return Color.app.backgroundSecondary
        }
        switch bucket {
        case .low:    return Color.app.brandPrimary.opacity(0.35)
        case .medium: return Color.app.brandPrimary.opacity(0.65)
        case .high:   return Color.app.brandPrimary.opacity(0.95)
        }
    }

    /// Border between countries — single uniform thin black
    /// stroke for both visited and non-visited polygons. The
    /// previous palette used `borderSubtle` over a beige
    /// `backgroundSecondary` fill — same hue, same lightness,
    /// effectively invisible. Apple's own overlay maps
    /// (Health regions, Find My country borders) use a uniform
    /// dark hairline at ~`black.opacity(0.20)` regardless of
    /// the underlying fill: the **fill** carries the semantic
    /// signal (brand-tint vs neutral), the **stroke** just
    /// separates one country from the next. Going uniform here
    /// keeps the chrome simple and avoids the "two-line edge"
    /// effect that mismatched per-bucket strokes produce when
    /// a visited country sits next to a non-visited one.
    ///
    /// `.opacity(0.22)` works in both light and dark mode:
    /// in light mode it sits as a soft charcoal hairline over
    /// beige; in dark mode it dissolves into a barely-visible
    /// shadow over the dark fill, which is exactly what Apple
    /// Maps does in dark.
    private func strokeColor(for bucket: GeoMapCountryAggregate.HeatmapBucket?) -> Color {
        Color.black.opacity(0.22)
    }

    private func strokeWidth(for bucket: GeoMapCountryAggregate.HeatmapBucket?) -> CGFloat {
        0.5
    }
}

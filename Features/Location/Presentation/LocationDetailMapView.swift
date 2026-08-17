import SwiftUI
import MapKit

/// "Detailed map" — drag-to-pin pick-a-place screen.
///
/// Layout:
/// ```
/// ┌─────────────────────────────┐
/// │  ←                  Select  │  ← top bar
/// │                             │
/// │           [pin]             │  ← Map (full bleed)
/// │                             │
/// │                             │
/// │                        🔍   │
/// │                        ＋   │  ← trailing control column
/// │                        －   │
/// │                        📍   │
/// │  ┌───────────────────────┐  │
/// │  │ City • Country        │  │
/// │  │ Full address line…    │  │
/// │  │ ─────────────────     │  │
/// │  │ Choose nearby     5 › │  │
/// │  └───────────────────────┘  │  ← address card
/// └─────────────────────────────┘
/// ```
///
/// The pin is rendered as a SwiftUI overlay (not a map annotation)
/// so it stays fixed in the screen centre while the map moves under
/// it. The view model owns the rest of the state.
public struct LocationDetailMapView: View {

    /// View-owned source of truth for the map's view model.
    ///
    /// CRITICAL: this is `@State`, not a passed-in `@Bindable`.
    /// Earlier we accepted the VM directly, which meant the parent
    /// (`AddRecordView`) had to construct it inline inside its
    /// `NavigationLink { LocationDetailMapView(viewModel: vm.makeDetailMapViewModel()) }`.
    /// SwiftUI re-evaluates that closure on every parent body
    /// re-render — and `AddRecordViewModel` is `@Observable`, so any
    /// state change there (typing in a field, custom-drink load,
    /// etc.) re-evaluates the body, allocating a fresh
    /// `LocationDetailMapViewModel` each time. The freshly-spawned
    /// VM had `address = nil` and `isGeocoding = true`, the user
    /// saw an eternal "Loading address…", and any geocoder success
    /// landed on a discarded VM. Owning the VM via `@State` keeps
    /// it alive across parent re-renders for the lifetime of this
    /// view's identity.
    @State private var viewModel: LocationDetailMapViewModel

    /// Search-result picker pushed when the user taps the magnifier.
    /// Built lazily because the search view model is per-presentation.
    /// The factory takes the current map coordinates so the
    /// completer biases by what the user is actually looking at,
    /// not whatever was on the form when AddRecord opened.
    private let searchViewModelFactory: (Location.Coordinates) -> LocationSearchViewModel
    private let onSelect: (Location.Place) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cameraPosition: MapCameraPosition
    /// Latest region surfaced by `onMapCameraChange`. The `+/-`
    /// zoom buttons read this to know the current span (MapKit
    /// doesn't expose it from `MapCameraPosition` directly), then
    /// rewrite `cameraPosition` with a halved or doubled span.
    @State private var currentRegion: MKCoordinateRegion
    @State private var searchViewModel: LocationSearchViewModel?
    @State private var showsNearbyPlacesSheet = false
    /// True between the first continuous camera callback and the
    /// gesture's `.onEnd`. Drives the pin's lift + shadow only.
    @State private var isMapMoving = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - viewModel: An autoclosure that produces the
    ///     `LocationDetailMapViewModel`. Evaluated **once**, the
    ///     first time this view is materialised; subsequent re-inits
    ///     of the surrounding `View` struct discard the new
    ///     autoclosure (SwiftUI's `@State` ignores re-supplied
    ///     `initialValue`s). The autoclosure keeps the call site
    ///     readable (`viewModel: vm.makeDetailMapViewModel()`).
    public init(
        viewModel: @autoclosure @escaping () -> LocationDetailMapViewModel,
        searchViewModelFactory: @escaping (Location.Coordinates) -> LocationSearchViewModel,
        onSelect: @escaping (Location.Place) -> Void
    ) {
        // `State(initialValue:)` evaluates its argument once;
        // subsequent inits of the parent `View` struct re-supply a
        // fresh `viewModel` autoclosure that is harmlessly ignored.
        let resolvedViewModel = viewModel()
        _viewModel = State(initialValue: resolvedViewModel)
        self.searchViewModelFactory = searchViewModelFactory
        self.onSelect = onSelect
        let initialRegion = MKCoordinateRegion(
            center: resolvedViewModel.coordinates.clCoordinate,
            latitudinalMeters: 800,
            longitudinalMeters: 800
        )
        self._cameraPosition = State(initialValue: .region(initialRegion))
        self._currentRegion = State(initialValue: initialRegion)
    }

    public var body: some View {
        ZStack {
            mapLayer
            centerPin
                // The center pin is purely decorative: a SwiftUI
                // overlay that renders the screen-centred drop-pin.
                // Disabling hit testing is critical — without it, the
                // VStack inside `centerPin` sits between the user's
                // finger and the underlying `Map`, swallowing pan
                // gestures and (visibly) leaving the camera frozen.
                .allowsHitTesting(false)
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar { toolbar }
        .navigationBarTitleDisplayMode(.inline)
        .task { viewModel.start() }
        .onChange(of: viewModel.cameraNudge) { _, _ in
            withAnimation(.easeInOut(duration: 0.35)) {
                cameraPosition = .region(nudgeRegion(centeredOn: viewModel.coordinates))
            }
        }
        // Light tap the moment the pin adopts a venue — the same
        // cue Apple Maps gives when a dragged pin snaps to a place.
        // Only on acquiring a snap; losing one is a by-product of
        // panning away and doesn't deserve its own feedback.
        .sensoryFeedback(trigger: viewModel.selectedPOIID) { old, new in
            (new != nil && new != old) ? .selection : nil
        }
        .onChange(of: viewModel.selectedPlace) { _, place in
            if let place {
                onSelect(place)
                dismiss()
            }
        }
        .sheet(item: $searchViewModel) { searchVM in
            NavigationStack {
                LocationSearchView(viewModel: searchVM, onCancel: {
                    searchViewModel = nil
                })
            }
            .presentationDetents([.large])
            .onChange(of: searchVM.pickedResult) { _, result in
                if let result {
                    viewModel.apply(searchResult: result)
                    searchViewModel = nil
                }
            }
        }
        .sheet(isPresented: $showsNearbyPlacesSheet) {
            NavigationStack {
                NearbyPlacesSheet(
                    pois: viewModel.nearbyPOIs,
                    knownPlaces: viewModel.nearbyKnownPlaces,
                    pinCoordinates: viewModel.coordinates,
                    selectedPOIID: viewModel.selectedPOIID,
                    onPick: { viewModel.selectPOI($0) },
                    onPickKnown: { viewModel.selectKnownPlace($0) }
                )
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Map

    private var mapLayer: some View {
        // `interactionModes: .all` is the default — being explicit
        // makes intent obvious and rules out accidental regressions
        // from a future refactor. We deliberately don't restrict
        // interactions: pan/zoom/rotate/tilt all feel natural for
        // pin-drop UX.
        // C100b: no custom POI dots — Apple's built-in map POIs
        // stay visible; our cached `nearbyPOIs` feed auto-snap and
        // the "Choose nearby" sheet only.
        Map(position: $cameraPosition, interactionModes: .all)
        .mapStyle(.standard(elevation: .flat))
        .mapControls {
            // iOS MapKit doesn't ship a native `+ / -` button (those
            // are macOS-only), so we render our own pair as floating
            // buttons in the bottom bar. What's available natively
            // on iOS — and what we surface here — is the compass
            // (resets rotation on tap) and the scale bar.
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            // Two writes per camera idle:
            //
            // 1. Push the new coordinates into the view model so the
            //    address card and `canSelect` can update.
            // 2. Stash the region for the custom zoom buttons to
            //    base their span calculations on.
            //
            // Crucially, we do **not** write `cameraPosition = .region(...)`
            // back here. `Map(position: $cameraPosition)` already mirrors
            // user-driven camera moves into the binding internally;
            // overwriting it from inside this callback creates a
            // self-referential write that — as observed in iOS 17/18 —
            // can poison the gesture pipeline so subsequent
            // `onMapCameraChange` callbacks fire with the same stale
            // region. Bug fixed in C38.1.
            viewModel.setCoordinates(Location.Coordinates(context.region.center))
            currentRegion = context.region
            // Span-half in metres ≈ latDelta * 111_000 / 2.
            let halfSpanMeters = context.region.span.latitudeDelta * 111_000 / 2
            viewModel.setViewport(halfSpanMeters: halfSpanMeters)
            if isMapMoving { isMapMoving = false }
        }
        // Second observer at `.continuous` frequency purely to drive
        // the pin's lift animation. Kept separate from the `.onEnd`
        // handler above so the expensive work (geocode scheduling,
        // POI policy) still runs once per gesture, not per frame.
        .onMapCameraChange(frequency: .continuous) { _ in
            if !isMapMoving { isMapMoving = true }
        }
        // Both overlays go through `safeAreaInset` rather than a
        // ZStack overlay: MapKit positions its required attribution
        // (Apple logo + "Legal" link) inside the safe area, so an
        // inset moves them above our chrome automatically. With the
        // previous ZStack the search button sat right on top of the
        // logo — a Maps-guidelines violation that would surface at
        // review time.
        .safeAreaInset(edge: .bottom) {
            addressCard
                .padding(.horizontal, AppSpacing.lg)
                .padding(.bottom, AppSpacing.lg)
        }
        // Controls live in a trailing column (Google / Yandex Maps
        // idiom) instead of a bottom row. Two wins: the bottom-left
        // corner stays free for the attribution, and a one-handed
        // grip reaches every control without crossing the screen.
        .safeAreaInset(edge: .trailing, alignment: .bottom) {
            controlColumn
                .padding(.trailing, AppSpacing.lg)
                .padding(.bottom, AppSpacing.sm)
        }
        .ignoresSafeArea(edges: .top)
    }

    /// Fixed screen-centre pin (C100b teardrop, C100c lift).
    ///
    /// Three parts, and each one earns its place:
    /// - **Anchor dot** at the exact centre — the coordinate being
    ///   committed. Without it the user can't tell whether the glyph
    ///   marks its tip or its middle.
    /// - **Teardrop glyph** lifted by half its height so the tip
    ///   lands on the dot rather than the bounding box centre.
    /// - **Shadow** that grows while the camera moves. The pin also
    ///   rises ~4pt, which is what sells the "the map slides, the pin
    ///   is fixed" model — the same trick Apple Maps uses when you
    ///   drag under a dropped pin. On Reduce Motion the lift is
    ///   skipped and only the (static) shadow remains.
    private var centerPin: some View {
        let lift: CGFloat = (isMapMoving && !reduceMotion) ? 4 : 0
        return ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.45))
                .frame(width: 6, height: 6)
            Image(app: .pinDrop)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(Color.app.brandPrimary)
                .shadow(
                    color: .black.opacity(isMapMoving ? 0.35 : 0.25),
                    radius: isMapMoving ? 7 : 4,
                    x: 0,
                    y: isMapMoving ? 5 : 2
                )
                .offset(y: -18 - lift)
        }
        .animation(.snappy(duration: 0.18), value: isMapMoving)
        .accessibilityHidden(true)
    }

    // MARK: - Address card

    private var addressCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.xs) {
                if viewModel.isGeocoding {
                    ProgressView()
                        .controlSize(.small)
                }
                if let flag = countryFlag {
                    Text(flag)
                        .font(.app.subheadline)
                        .accessibilityHidden(true)
                }
                Text(addressTitle)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                // C100a: inline retry next to the failure title.
                // The user got "couldn't load address" — instead of
                // forcing them to pan the camera around to trigger
                // a fresh geocode, give them a one-tap recovery.
                // The Select button stays enabled (canSelect now
                // tolerates the no-address path with a coordinates-
                // fallback Place), so this is purely an "try again"
                // for users who'd rather have a real address.
                if viewModel.geocodingError != nil, !viewModel.isGeocoding {
                    Spacer(minLength: 0)
                    Button {
                        viewModel.retryGeocode()
                    } label: {
                        Text("location.action.retry")
                            .font(.app.footnote.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.app.brandPrimary)
                    .accessibilityIdentifier("locationDetail.retryGeocode")
                }
            }
            if let district = viewModel.address?.district, !district.isEmpty {
                Text(district)
                    .font(.app.caption1.weight(.medium))
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)
            }
            // C100c: `textPrimary`, not `textSecondary`. Over a
            // material laid on live map tiles the secondary tone
            // dropped below a comfortable reading contrast — this is
            // the line the user actually verifies before committing
            // a place, so it gets full weight, matching the address
            // row in the wizard's step 2.
            Text(addressSubtitle)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)

            nearbyAction
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.md)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .appShadow(.strong)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("locationDetail.addressCard")
    }

    /// "Not this place?" escape hatch, plus the nearby-lookup
    /// progress state.
    ///
    /// Separated from the address block by a divider (C100c): as a
    /// bare fourth line of text it read as part of the address and
    /// users missed it entirely, even though it is the only way to
    /// reach a named venue when the pin lands mid-pavement. The
    /// divider makes it a distinct action zone without introducing a
    /// second filled button competing with "Select" in the toolbar.
    @ViewBuilder
    private var nearbyAction: some View {
        let choiceCount = viewModel.nearbyPOIs.count + viewModel.nearbyKnownPlaces.count
        if choiceCount > 0 {
            Divider()
                .padding(.vertical, AppSpacing.xs)

            Button {
                showsNearbyPlacesSheet = true
            } label: {
                HStack(spacing: AppSpacing.xs) {
                    Image(app: .list)
                        .font(.system(size: 12, weight: .semibold))
                    Text("location.nearby.choose")
                        .font(.app.footnote.weight(.semibold))
                    Spacer(minLength: 0)
                    Text("\(choiceCount)")
                        .font(.app.caption1.weight(.semibold))
                        .monospacedDigit()
                    Image(app: .chevronRight)
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Color.app.brandPrimary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("locationDetail.chooseNearby")
        } else if viewModel.isLoadingPOIs {
            // Only shown while the list is still empty — once we have
            // results, a refresh in the background shouldn't make the
            // card jump between two layouts on every pan.
            Divider()
                .padding(.vertical, AppSpacing.xs)

            HStack(spacing: AppSpacing.xs) {
                ProgressView()
                    .controlSize(.mini)
                Text("location.nearby.loading")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
    }

    private var addressTitle: String {
        if let address = viewModel.address {
            if let poi = address.pointOfInterestName, !poi.isEmpty { return poi }
            if let city = address.cityName, !city.isEmpty {
                if let country = address.countryName, !country.isEmpty {
                    return "\(city), \(country)"
                }
                return city
            }
            return address.formattedAddress
        }
        if viewModel.geocodingError != nil {
            return NSLocalizedString("location.address.error", comment: "")
        }
        return NSLocalizedString("location.address.loading", comment: "")
    }

    private var addressSubtitle: String {
        if let address = viewModel.address {
            return address.formattedAddress
        }
        // Coordinates as a placeholder while we wait for the
        // first reverse-geocode. The user gets _something_
        // structurally similar to the address line so the card
        // doesn't shift in height when the result arrives.
        return String(format: "%.4f, %.4f", viewModel.coordinates.latitude, viewModel.coordinates.longitude)
    }

    /// Country flag emoji derived from the geocoded ISO 3166-1
    /// alpha-2 code. Apple's emoji renderer pairs two regional-
    /// indicator code points to produce the flag glyph; same
    /// trick used by Maps, Calendar, etc. Returns `nil` when we
    /// don't have a code yet (loading) or when the code isn't
    /// recognisable as a 2-letter alpha string.
    private var countryFlag: String? {
        guard
            let code = viewModel.address?.countryCode,
            code.count == 2,
            code.allSatisfy({ $0.isLetter })
        else { return nil }
        let upper = code.uppercased().unicodeScalars
        var flag = ""
        for scalar in upper {
            // Regional Indicator Symbols start at 0x1F1E6 ('A').
            guard let regional = Unicode.Scalar(0x1F1E6 + (scalar.value - 65)) else {
                return nil
            }
            flag.unicodeScalars.append(regional)
        }
        return flag
    }

    // MARK: - Control column (search + zoom + locate me)

    /// Vertical stack of map tools pinned to the trailing edge.
    ///
    /// Replaced the C99 bottom row in C100c. The row spanned the full
    /// width and therefore had to share the bottom strip with Apple's
    /// attribution; the column frees that corner entirely. Order is
    /// by frequency, closest-to-thumb last: search (rare) on top,
    /// zoom in the middle, locate-me (most used) at the bottom.
    /// Zoom keeps its pair tight (`xs`) so it reads as one stepper,
    /// as in Google Maps.
    private var controlColumn: some View {
        VStack(spacing: AppSpacing.md) {
            MapFloatingButton(icon: .search) {
                searchViewModel = searchViewModelFactory(viewModel.coordinates)
            }
            .accessibilityLabel("location.action.search")
            .accessibilityIdentifier("locationDetail.search")

            // Custom +/- zoom stepper. iOS's SwiftUI Map doesn't ship
            // a native one (macOS-only). We halve / double the
            // latitudinal span on each tap and animate the camera
            // into the new region so the zoom feels physical.
            VStack(spacing: AppSpacing.xs) {
                MapFloatingButton(icon: .add) {
                    zoom(by: 0.5)
                }
                .accessibilityLabel("location.action.zoomIn")
                .accessibilityIdentifier("locationDetail.zoomIn")

                MapFloatingButton(icon: .remove) {
                    zoom(by: 2.0)
                }
                .accessibilityLabel("location.action.zoomOut")
                .accessibilityIdentifier("locationDetail.zoomOut")
            }

            MapFloatingButton(icon: .locationOn) {
                viewModel.centerOnUser()
            }
            .overlay {
                if viewModel.isLocatingUser {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.app.brandPrimary)
                }
            }
            .accessibilityLabel("location.action.locateMe")
            .accessibilityIdentifier("locationDetail.locateMe")
        }
        .alert(
            "location.error.title",
            isPresented: locationErrorBinding,
            presenting: viewModel.locationError
        ) { error in
            Button("location.action.ok", role: .cancel) {
                viewModel.dismissLocationError()
            }
        } message: { error in
            Text(error.localizedMessageKey)
        }
    }

    private var locationErrorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.locationError != nil },
            set: { newValue in
                if !newValue { viewModel.dismissLocationError() }
            }
        )
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                dismiss()
            } label: {
                Image(app: .back)
            }
            .accessibilityIdentifier("locationDetail.back")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("location.action.select") {
                viewModel.select()
            }
            .fontWeight(.semibold)
            .disabled(!viewModel.canSelect)
            .accessibilityIdentifier("locationDetail.select")
        }
    }

    // MARK: - Helpers

    /// Region for a view-model-driven recentre (search result picked,
    /// locate-me, nearby place chosen).
    ///
    /// Keeps the user's current span instead of the old hardcoded
    /// 800 m: someone who zoomed into a courtyard to place their pin
    /// precisely was getting yanked back out to street level every
    /// time the model nudged the camera. The span is only clamped
    /// when it's so wide that the new centre would be an invisible
    /// speck (> ~11 km), in which case we fall back to a
    /// neighbourhood view.
    private func nudgeRegion(centeredOn coordinates: Location.Coordinates) -> MKCoordinateRegion {
        let maxDelta = 0.1 // ≈ 11 km of latitude
        let current = currentRegion.span
        guard current.latitudeDelta <= maxDelta else {
            return MKCoordinateRegion(
                center: coordinates.clCoordinate,
                latitudinalMeters: 800,
                longitudinalMeters: 800
            )
        }
        return MKCoordinateRegion(center: coordinates.clCoordinate, span: current)
    }

    /// Multiplies the current latitudinal/longitudinal span by
    /// `factor` and re-centres on the existing pin coordinates.
    /// `factor < 1` zooms in (smaller span = closer view), `> 1`
    /// zooms out. Clamped between 50 m and 500 km so a runaway
    /// double-tap can't send the camera into space (or implode it
    /// inside a meter).
    private func zoom(by factor: Double) {
        let span = currentRegion.span
        let clamp: (Double) -> Double = { degrees in
            // Conservative degree clamps: ~0.0005° lat ≈ 50m,
            // ~5° lat ≈ 555km. Longitude bounds intentionally
            // looser; near poles MapKit handles it.
            min(max(degrees, 0.0005), 5.0)
        }
        let newSpan = MKCoordinateSpan(
            latitudeDelta: clamp(span.latitudeDelta * factor),
            longitudeDelta: clamp(span.longitudeDelta * factor)
        )
        let newRegion = MKCoordinateRegion(
            center: viewModel.coordinates.clCoordinate,
            span: newSpan
        )
        currentRegion = newRegion
        withAnimation(.easeInOut(duration: 0.25)) {
            cameraPosition = .region(newRegion)
        }
    }
}

// MARK: - Search view model identity for `.sheet(item:)`

extension LocationSearchViewModel: Identifiable {
    /// Stable per-instance identity used by SwiftUI's `.sheet(item:)`
    /// presentation. We don't reuse view models, so object-pointer
    /// identity is good enough. Marked `nonisolated` so the
    /// conformance doesn't cross actor boundaries — `ObjectIdentifier`
    /// only reads the pointer, no isolated state.
    public nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

// MARK: - Error copy

private extension Location.CurrentLocationError {
    var localizedMessageKey: LocalizedStringKey {
        switch self {
        case .permissionDenied:    return "location.error.permission"
        case .locationUnavailable: return "location.error.unavailable"
        case .timedOut:            return "location.error.timeout"
        case .underlying:          return "location.error.unknown"
        }
    }
}

#if DEBUG
#Preview("Detail Map") {
    NavigationStack {
        LocationDetailMapView(
            viewModel: LocationDetailMapViewModel(
                initialCoordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.1240),
                placeTypeID: "cafe",
                geocodingService: Location.GeocodingServiceMock(),
                currentLocationProvider: Location.CurrentLocationProviderMock(),
                nearbyPOIService: Location.NearbyPOIServiceMock()
            ),
            searchViewModelFactory: { _ in
                LocationSearchViewModel(
                    searchService: Location.PlaceSearchServiceMock()
                )
            },
            onSelect: { _ in }
        )
    }
}
#endif

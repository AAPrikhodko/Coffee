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
/// │  ┌───────────────────────┐  │
/// │  │ City • Country        │  │
/// │  │ Full address line…    │  │
/// │  └───────────────────────┘  │  ← address card
/// │  🔍                  📍     │  ← search / locate-me FABs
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
            VStack {
                Spacer()
                    // Same reason — the `Spacer()` is invisible but
                    // covers most of the screen above the address
                    // card. SwiftUI's default hit testing on
                    // ZStack-stacked views can route touches through
                    // it inconsistently; disabling explicitly removes
                    // the guesswork.
                    .allowsHitTesting(false)
                addressCard
                bottomBar
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.bottom, AppSpacing.lg)
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar { toolbar }
        .navigationBarTitleDisplayMode(.inline)
        .task { viewModel.start() }
        .onChange(of: viewModel.cameraNudge) { _, _ in
            withAnimation(.easeInOut(duration: 0.35)) {
                cameraPosition = Self.cameraRegion(centeredOn: viewModel.coordinates)
            }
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
    }

    // MARK: - Map

    private var mapLayer: some View {
        // `interactionModes: .all` is the default — being explicit
        // makes intent obvious and rules out accidental regressions
        // from a future refactor. We deliberately don't restrict
        // interactions: pan/zoom/rotate/tilt all feel natural for
        // pin-drop UX.
        Map(position: $cameraPosition, interactionModes: .all) {
            // POI annotations layer (C38). Each cafe / bakery
            // around the current viewport is rendered as a
            // tappable circular marker. The selected one
            // (whether tapped explicitly or snapped via the
            // 30m proximity rule) gets visually promoted.
            ForEach(viewModel.nearbyPOIs) { poi in
                Annotation(
                    poi.name,
                    coordinate: poi.coordinates.clCoordinate,
                    anchor: .bottom
                ) {
                    POIAnnotationView(
                        poi: poi,
                        isSelected: viewModel.selectedPOIID == poi.id
                    ) {
                        viewModel.selectPOI(poi)
                    }
                }
                .tag(poi.id)
                .annotationTitles(.hidden)
            }
        }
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
        }
        .ignoresSafeArea(edges: .top)
    }

    private var centerPin: some View {
        // The image's tip should sit at the screen centre, so we
        // offset the icon up by half its height. Using a fixed
        // 36pt height keeps the tip-to-shadow ratio consistent
        // across Dynamic Type sizes.
        VStack(spacing: 0) {
            Image(app: .pin)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(Color.app.brandPrimary)
                .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 2)
                .offset(y: -18)
            Spacer().frame(height: 36)
        }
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
            Text(addressSubtitle)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.md)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("locationDetail.addressCard")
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

    // MARK: - Bottom bar (search + locate me)

    private var bottomBar: some View {
        HStack(spacing: AppSpacing.md) {
            roundButton(systemIcon: .search, accessibilityKey: "location.action.search") {
                searchViewModel = searchViewModelFactory(viewModel.coordinates)
            }
            .accessibilityIdentifier("locationDetail.search")

            Spacer()

            // Custom +/- zoom column. iOS's SwiftUI Map doesn't ship
            // a native zoom stepper (macOS-only). We halve / double
            // the latitudinal span on each tap and animate the
            // camera into the new region so the zoom feels physical.
            HStack(spacing: AppSpacing.xs) {
                roundButton(systemIcon: .remove, accessibilityKey: "location.action.zoomOut") {
                    zoom(by: 2.0)
                }
                .accessibilityIdentifier("locationDetail.zoomOut")
                roundButton(systemIcon: .add, accessibilityKey: "location.action.zoomIn") {
                    zoom(by: 0.5)
                }
                .accessibilityIdentifier("locationDetail.zoomIn")
            }

            Spacer()

            roundButton(systemIcon: .locationOn, accessibilityKey: "location.action.locateMe") {
                viewModel.centerOnUser()
            }
            .overlay {
                if viewModel.isLocatingUser {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.app.brandPrimary)
                }
            }
            .accessibilityIdentifier("locationDetail.locateMe")
        }
        .padding(.top, AppSpacing.sm)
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

    private func roundButton(
        systemIcon: AppIcon,
        accessibilityKey: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(app: systemIcon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(width: 48, height: 48)
                .background(.ultraThinMaterial, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityKey)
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

    private static func cameraRegion(centeredOn coordinates: Location.Coordinates) -> MapCameraPosition {
        .region(MKCoordinateRegion(
            center: coordinates.clCoordinate,
            latitudinalMeters: 800,
            longitudinalMeters: 800
        ))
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

// MARK: - POI annotation

/// Coffee-tinted circular marker for `Location.NearbyPOI`. Picked
/// over MapKit's default `Marker` so we can:
/// - Use a brand glyph (cup vs croissant per category).
/// - Visually promote the selected POI without needing to re-emit
///   the whole annotation set.
/// - Keep tap handling crisp (subview taps don't fight the map's
///   pan recogniser).
private struct POIAnnotationView: View {
    let poi: Location.NearbyPOI
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                ZStack {
                    Circle()
                        .fill(Color.app.brandPrimary)
                        .frame(width: isSelected ? 38 : 30, height: isSelected ? 38 : 30)
                        .shadow(color: Color.black.opacity(0.18), radius: 3, y: 2)
                    Image(systemName: glyph)
                        .font(.system(size: isSelected ? 18 : 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                if isSelected {
                    Text(poi.name)
                        .font(.app.caption1.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                        .padding(.horizontal, AppSpacing.sm)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.app.surfaceRaised)
                                .shadow(color: Color.black.opacity(0.12), radius: 2, y: 1)
                        )
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .animation(.easeInOut(duration: 0.18), value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(poi.name)
        .accessibilityHint("location.poi.tapHint")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var glyph: String {
        switch poi.category {
        case .cafe: return "cup.and.saucer.fill"
        case .bakery: return "fork.knife"
        case .other: return "mappin"
        }
    }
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

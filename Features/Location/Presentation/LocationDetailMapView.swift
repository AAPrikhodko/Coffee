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

    @Bindable var viewModel: LocationDetailMapViewModel
    /// Search-result picker pushed when the user taps the magnifier.
    /// Built lazily because the search view model is per-presentation.
    private let searchViewModelFactory: () -> LocationSearchViewModel
    private let onSelect: (Location.Place) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cameraPosition: MapCameraPosition
    @State private var searchViewModel: LocationSearchViewModel?

    public init(
        viewModel: LocationDetailMapViewModel,
        searchViewModelFactory: @escaping () -> LocationSearchViewModel,
        onSelect: @escaping (Location.Place) -> Void
    ) {
        self.viewModel = viewModel
        self.searchViewModelFactory = searchViewModelFactory
        self.onSelect = onSelect
        self._cameraPosition = State(
            initialValue: Self.cameraRegion(centeredOn: viewModel.coordinates)
        )
    }

    public var body: some View {
        ZStack {
            mapLayer
            centerPin
            VStack {
                Spacer()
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
        Map(position: $cameraPosition, interactionModes: [.pan, .zoom, .rotate])
            .mapStyle(.standard(elevation: .flat))
            .onMapCameraChange(frequency: .onEnd) { context in
                viewModel.setCoordinates(Location.Coordinates(context.region.center))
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
                Text(addressTitle)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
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
        return String(format: "%.4f, %.4f", viewModel.coordinates.latitude, viewModel.coordinates.longitude)
    }

    // MARK: - Bottom bar (search + locate me)

    private var bottomBar: some View {
        HStack {
            roundButton(systemIcon: .search, accessibilityKey: "location.action.search") {
                searchViewModel = searchViewModelFactory()
            }
            .accessibilityIdentifier("locationDetail.search")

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
    let container = ServiceContainer.preview()
    return NavigationStack {
        LocationDetailMapView(
            viewModel: LocationDetailMapViewModel(
                initialCoordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.1240),
                placeTypeID: "cafe",
                geocodingService: container.geocodingService,
                currentLocationProvider: Location.CurrentLocationProviderMock()
            ),
            searchViewModelFactory: {
                LocationSearchViewModel(
                    searchService: Location.PlaceSearchServiceMock()
                )
            },
            onSelect: { _ in }
        )
    }
}
#endif

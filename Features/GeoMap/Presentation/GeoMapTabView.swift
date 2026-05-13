import SwiftUI

/// Root view of the GeoMap tab (C59 → C60 → C60 polish v1 → C61 → C62 → C63).
///
/// What's wired
/// ------------
///
/// **C59:**
/// - `LocationsMapView` (UIKit-bridged `MKMapView` with
///   `MKClusterAnnotation` clustering — see file doc).
/// - VM lifecycle (`.task { await viewModel.start() }`) so the
///   live records stream lights up the moment the tab appears.
///
/// **C60 polish v1:**
/// - **Pin without callout** — tap on a pin opens the unified
///   records sheet directly (no intermediate floating bubble).
///   This is the Apple Maps "Photo Walks" / Find My pattern.
/// - **Cluster tap → animated zoom-in**, with a graceful
///   fallback to the records sheet for clusters whose members
///   share GPS coordinates (further zoom can't separate them).
/// - **Full-screen map without nav bar** — the entire safe
///   area belongs to the map. All chrome (action buttons,
///   future mode-switcher) lives as floating overlays, matching
///   Apple Maps' canonical layout.
/// - **Floating action stack (bottom-trailing):**
///     - **Map style** — toggle between standard and hybrid.
///     - **Center on user** — `MKMapView.userLocation`-aware
///       centering, no-ops gracefully when permission isn't
///       granted yet.
///     - **Fit all pins** — re-runs the initial zoom-to-fit
///       camera, scoped to current pins only.
///   Buttons sit above the tab bar via `.safeAreaPadding(.bottom)`
///   so they don't collide with iPhone Home Indicator chrome.
/// - **Unified records sheet** — pin tap and cluster GPS-overlap
///   fallback both drive the same `GeoMapRecordsSheet` via
///   `viewModel.recordsSheetSelection` (Identifiable wrapper
///   over `[Record.id]`), with `List + ChartsRecordRow` plus
///   swipe-to-delete with confirm.
///
/// **C63 (current):**
/// - **`StatsOverlayPill`** — floating top-center "Geo Stats"
///   pill (D30). Shows three at-a-glance counters
///   (cups · cities · countries) with a chevron affordance;
///   tap opens the basic stats sheet. Hidden when the user
///   has zero records (D36 promo card lands in C65).
/// - **`BasicGeoStatsSheet`** — `.medium`-only bottom sheet
///   with three metric tiles + favourite city highlight.
///   Background interaction enabled so the user can keep
///   panning the map under the sheet.
///
/// What's deliberately deferred
/// ----------------------------
///
/// - **C64** — Full GeoStatsSheet (`.large`): top-5 countries
///   with flags, top-5 cities, first/last sip timeline, drink-
///   type breakdown, FX-aware spend total. The "See full stats"
///   button that opens it lands in `BasicGeoStatsSheet` at the
///   same time.
/// - **C65** — Floating Add-coffee CTA, mode-switcher pill
///   replacement, empty-state promo card, E3 long-press →
///   "Add coffee here".
/// - **Search** — own future C-checkpoint after C61–C65 ship.
public struct GeoMapTabView: View {

    @State private var viewModel: GeoMapTabViewModel
    private let appCatalogs: AppCatalogs
    /// Source of country polygons for the Countries-mode renderer
    /// (C61). Held by the view rather than threaded through the
    /// VM because (a) loads are session-immutable, (b) the actor
    /// caches across tab/mode toggles, (c) VM keeps a clean
    /// "records-only" surface — same call we make for any other
    /// session-static catalogue.
    private let countryGeometryRepository: any CountryGeometryRepository

    /// C62: factory for the AddRecord sheet that the country
    /// detail sheet's "Add coffee in {Country}" CTA presents
    /// (unvisited-state branch). Built in `RootView` so it can
    /// capture `homeViewModel.makeAddRecordViewModel(...)` with
    /// the shared `services` bundle — same shape `MainTabView`
    /// uses for `makeCalendarAddRecord`.
    ///
    /// **No country-prefill in v1.** The closure takes no args
    /// today; full pre-fill of `place.countryCode` requires a
    /// `prefilledCountryHint` plumb-through into the
    /// AddRecord place picker (which currently demands
    /// non-optional `coordinates + address`). That refactor
    /// lands together with C65's long-press → "Add coffee
    /// here" since both share the same "pre-position the place
    /// picker from a map gesture" use case.
    private let makeAddRecord: @MainActor () -> AddRecordViewModel

    /// Map style binding lives here (not in the VM) because it's
    /// pure UI state — VM-tests have no stake in it, and the
    /// representable owns its own coordinator copy via the
    /// `mapStyle` parameter.
    @State private var mapStyle: GeoMapStyle = .standard

    /// Increment-counter trigger for "fit all pins". Each
    /// increment requests one animated `setRegion` to the bounds
    /// of the current pin snapshot. Counter pattern (vs imperative
    /// method on the representable) is the SwiftUI-native way to
    /// poke a `UIViewRepresentable` from outside.
    @State private var recenterTrigger: Int = 0

    /// Same shape for "center on user location".
    @State private var centerOnUserTrigger: Int = 0

    /// Drives the AddRecord sheet presented from the country
    /// detail sheet's CTA. `nil` ⇒ no sheet. Same lazy-build
    /// pattern Calendar uses (`addRecordViewModel` lives on
    /// the view, not the VM, so the draft seed is captured at
    /// tap time).
    @State private var addRecordViewModel: AddRecordViewModel?

    public init(
        viewModel: GeoMapTabViewModel,
        appCatalogs: AppCatalogs,
        countryGeometryRepository: any CountryGeometryRepository,
        makeAddRecord: @escaping @MainActor () -> AddRecordViewModel
    ) {
        self._viewModel = State(initialValue: viewModel)
        self.appCatalogs = appCatalogs
        self.countryGeometryRepository = countryGeometryRepository
        self.makeAddRecord = makeAddRecord
    }

    public var body: some View {
        ZStack {
            mapContent
                .ignoresSafeArea()

            // C63: floating "Geo Stats" pill at the top of the map.
            // Lives in the topmost ZStack layer so it sits above the
            // map but below modal sheets. Hidden when the user has
            // zero records (D36's promo card lands in C65).
            VStack(spacing: 0) {
                if viewModel.stats.totalCups > 0 {
                    StatsOverlayPill(stats: viewModel.stats) {
                        viewModel.presentStatsSheet()
                    }
                    .padding(.top, AppSpacing.sm)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .top)

            // Bottom chrome — mode switcher always; map-style /
            // centre-on-me / fit-all in Locations mode only (Countries
            // mode has fixed flat style + its own visited-bbox camera).
            VStack {
                Spacer(minLength: 0)
                VStack(spacing: AppSpacing.sm) {
                    modeSwitcher
                    if viewModel.selectedMode == .locations {
                        bottomActionBar
                    }
                }
                .padding(.horizontal, AppSpacing.md)
                .padding(.bottom, AppSpacing.md)
            }
        }
        // C60 polish v1: full-screen map. The standard navbar
        // would split the screen at the top edge and steal real
        // estate for a static title that adds nothing. Hidden via
        // toolbar visibility so the host `NavigationStack`
        // (created in `MainTabView`) doesn't reserve the bar.
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await viewModel.start()
        }
        // C61 polish v2: eager preload of country polygons.
        // The bundled JSON is ~2 MB and takes 100-300 ms to parse
        // through `MKGeoJSONDecoder` on first read. By kicking
        // the load off the moment the GeoMap tab opens — even
        // before the user thinks about toggling to Countries —
        // we ensure the parse is almost always finished by the
        // time the toggle happens, avoiding the "blank map for a
        // second" effect. The repository actor caches, so this is
        // a free no-op on subsequent openings of the tab.
        // `.utility` priority because we don't want to compete
        // with the real-time records stream the VM kicked off
        // above. `try?` because if the load fails the live view
        // will surface the error itself via `loadError`.
        .task(priority: .utility) {
            _ = try? await countryGeometryRepository.loadAll()
        }
        // Unified records sheet — pin tap (1 record) and cluster
        // GPS-overlap fallback (N records) both drive this. The
        // `Identifiable` wrapper means SwiftUI auto-dismisses on
        // `selection = nil` (e.g. after the VM's
        // `cleanupRecordsSheetIfEmpty` fires) without us flipping
        // a `@State Bool`.
        .sheet(item: $viewModel.recordsSheetSelection) { _ in
            GeoMapRecordsSheet(
                records: viewModel.recordsForCurrentSheet(),
                catalogs: appCatalogs,
                customDrinkTypes: viewModel.customDrinkTypes,
                onDelete: { record in
                    await viewModel.deleteRecord(record)
                }
            )
        }
        // C62: country detail sheet. Open from a polygon tap
        // in Countries mode (`CountriesMapView` → `onCountryTap`
        // → `viewModel.presentCountry(iso:)`). Renders either
        // the visited list or the unvisited CTA based on
        // whether the VM has an aggregate for this ISO.
        .sheet(item: $viewModel.selectedCountry) { selection in
            CountryDetailSheet(
                iso: selection.iso,
                aggregate: viewModel.countryAggregates[selection.iso],
                records: viewModel.recordsForCountry(iso: selection.iso),
                catalogs: appCatalogs,
                customDrinkTypes: viewModel.customDrinkTypes,
                onDelete: { record in
                    await viewModel.deleteRecord(record)
                },
                onAddCoffee: {
                    presentAddRecord()
                }
            )
        }
        // AddRecord sheet driven by the country sheet's CTA.
        // `Identifiable` binding means dismiss happens
        // automatically when `addRecordViewModel = nil`.
        .sheet(item: $addRecordViewModel) { vm in
            AddRecordView(viewModel: vm)
        }
        // C63: basic GeoStats sheet (`.medium` only). Triggered
        // by the `StatsOverlayPill` tap. The full GeoStats sheet
        // (top-5 countries, drink breakdown, FX-aware spend)
        // ships in C64 and is reached from a "See full stats"
        // button this sheet will gain at the same time.
        .sheet(isPresented: $viewModel.isStatsSheetPresented) {
            BasicGeoStatsSheet(stats: viewModel.stats) {
                viewModel.dismissStatsSheet()
            }
        }
    }

    // MARK: - Add coffee CTA

    /// Two-step transition out of the country sheet into the
    /// AddRecord sheet:
    ///
    /// 1. Drop `selectedCountry` so the country detail sheet
    ///    starts dismissing.
    /// 2. After a short delay (matching the system sheet-
    ///    dismissal animation), build a fresh AddRecord VM and
    ///    bind it — SwiftUI then animates the AddRecord sheet
    ///    in from the bottom.
    ///
    /// The brief sleep avoids the SwiftUI quirk where rebinding
    /// `.sheet(item:)` while another sheet is mid-dismiss can
    /// cause the new sheet to flash in late or not at all on
    /// some iOS versions. Same pattern legacy
    /// `View/Tabs/GeoMap/GeoMapTabView.swift` used; modern
    /// SwiftUI sheet stacking is friendlier than legacy iOS,
    /// but the explicit delay keeps the transition smooth
    /// across the iOS 17.4 / 18 mix our supported devices run.
    private func presentAddRecord() {
        viewModel.selectedCountry = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            addRecordViewModel = makeAddRecord()
        }
    }

    // MARK: - Map content (mode-conditional)

    /// Switches between the two map renderers based on
    /// `viewModel.selectedMode`. Locations carries clustering
    /// + camera triggers; Countries carries heatmap + lazy
    /// polygon load. Wrapped in `@ViewBuilder` so SwiftUI
    /// rebuilds the underlying map when the mode toggles
    /// (tearing down `MKMapView` is intentional — the two
    /// modes are different MapKit contexts).
    @ViewBuilder
    private var mapContent: some View {
        switch viewModel.selectedMode {
        case .locations:
            LocationsMapView(
                pins: viewModel.pins,
                mapStyle: mapStyle,
                recenterTrigger: recenterTrigger,
                centerOnUserTrigger: centerOnUserTrigger,
                onPresentRecord: { id in
                    viewModel.presentRecord(byID: id)
                },
                onPresentClusterRecords: { ids in
                    viewModel.presentRecords(byIDs: ids)
                }
            )
        case .countries:
            CountriesMapView(
                aggregates: viewModel.countryAggregates,
                repository: countryGeometryRepository,
                onCountryTap: { iso in
                    viewModel.presentCountry(iso: iso)
                }
            )
        }
    }

    // MARK: - Mode switcher (C61 — temporary, polished pill in C65)

    /// Plain `Picker(.segmented)` over `GeoMapMode`. **This is
    /// intentionally minimal** — C65 replaces it with the
    /// floating Apple Maps-style mode pill (D29 from the kickoff)
    /// alongside the Add-coffee CTA and empty state. Shipping a
    /// segmented control here in C61 means the user can actually
    /// see the work without us bundling C65 prematurely.
    ///
    /// Why glass-material capsule background
    /// -------------------------------------
    ///
    /// Sits flush over the map, so `.ultraThinMaterial` keeps it
    /// readable in both light and dark map styles without the
    /// segmented-picker's default opaque rectangle drawing a hard
    /// chrome edge over the world.
    private var modeSwitcher: some View {
        Picker("", selection: modeBinding) {
            ForEach(GeoMapMode.allCases) { mode in
                Label(LocalizedStringKey(mode.localizationKey), systemImage: mode.symbolName)
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .accessibilityLabel("geoMap.mode.switcher.a11y")
    }

    /// Routes selection through `viewModel.setMode(_:)` so the VM
    /// can clear cross-mode sheet state (records sheet, country
    /// sheet) on toggle — same contract Calendar / Charts use for
    /// their state-clearing setters.
    private var modeBinding: Binding<GeoMapMode> {
        Binding(
            get: { viewModel.selectedMode },
            set: { newValue in
                viewModel.setMode(newValue)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        )
    }

    // MARK: - Bottom action bar

    /// Horizontal row of floating round buttons over the map —
    /// same shape and material as the AddRecord map preview
    /// (`LocationDetailMapView.bottomBar`). Map style on the
    /// left (frequency: low — set once and forget), the
    /// camera-centric pair on the right (used often).
    ///
    /// Why round 48×48 `.ultraThinMaterial` circles (not the
    /// earlier capsule)
    /// --------------------------------------------------------
    ///
    /// The user picked the AddRecord pattern as the canonical
    /// look for floating map controls in this app. Keeping both
    /// surfaces visually identical means the user reads the
    /// buttons as "the same kind of thing" wherever they appear.
    /// Apple Maps itself uses round translucent circles for
    /// floating actions (compass, location arrow, 3D tilt) —
    /// the capsule was a one-off departure that didn't earn
    /// its place.
    private var bottomActionBar: some View {
        HStack(spacing: AppSpacing.md) {
            mapStyleButton
            Spacer()
            HStack(spacing: AppSpacing.sm) {
                centerOnUserButton
                fitAllButton
            }
        }
    }

    private var mapStyleButton: some View {
        roundButton(
            symbolName: mapStyle.symbolName,
            accessibilityKey: "geoMap.actions.mapStyle.a11y",
            isEnabled: true
        ) {
            withAnimation(.snappy(duration: 0.20)) {
                mapStyle = (mapStyle == .standard) ? .hybrid : .standard
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .accessibilityValue(Text(mapStyle.localizationKey))
    }

    private var centerOnUserButton: some View {
        roundButton(
            symbolName: "location.fill",
            accessibilityKey: "geoMap.actions.centerOnMe.a11y",
            isEnabled: true
        ) {
            centerOnUserTrigger &+= 1
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private var fitAllButton: some View {
        roundButton(
            symbolName: "scope",
            accessibilityKey: "geoMap.actions.fitAll.a11y",
            isEnabled: !viewModel.pins.isEmpty
        ) {
            recenterTrigger &+= 1
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// Round 48×48 `.ultraThinMaterial` circle — exact mirror of
    /// `LocationDetailMapView.roundButton(...)` so the AddRecord
    /// map preview and the GeoMap tab share one visual idiom.
    /// Reproduced here (instead of imported) because the helper
    /// in `LocationDetailMapView` is `private`; consolidation
    /// into the design system (`MapFloatingButton`) is queued as
    /// its own polish step alongside `SwipeableListRow`.
    private func roundButton(
        symbolName: String,
        accessibilityKey: LocalizedStringKey,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.app.brandPrimary : Color.app.textTertiary)
                .frame(width: 48, height: 48)
                .background(.ultraThinMaterial, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityKey)
    }
}

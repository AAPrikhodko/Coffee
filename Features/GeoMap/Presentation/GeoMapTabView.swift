import SwiftUI

/// Root view of the GeoMap tab (C59 → C60 → C60 polish v1 → C61 → C62 → C63 → C64 → C64 polish v1).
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
/// **C63:**
/// - **`StatsOverlayPill`** — floating top-center "Geo Stats"
///   pill (D30). Shows three at-a-glance counters
///   (cups · cities · countries) with a chevron affordance;
///   tap opens the GeoStats sheet. Hidden when the user has
///   zero records (D36 promo card lands in C65).
///
/// **C64 + C64 polish v1 (current):**
/// - **`GeoStatsSheet`** — unified `.medium`-only bottom sheet.
///   Polish v1 retunes the layout around a narrative-first
///   shape: hero phrase at the top ("You've visited N
///   countries, M cities and drunk K cups of coffee!" with
///   `.contentTransition(.numericText)` count-up), two
///   toggleable lens-tiles (Cities / Countries — Cups was
///   removed because it has no meaningful own leaderboard),
///   hint copy ("Tap a metric to see top stats"), and a
///   slide-down leaderboard reveal scoped to the active lens.
///   Top-3 entries get 🥇🥈🥉 medals, ranks 4–5 get a faded
///   numeric label. Coverage line ("X of 195 countries") is
///   shown only when the Countries lens is active. **Country
///   drill-down was removed** — leaderboard rows are pure-info,
///   the existing polygon-tap entry point in Countries mode
///   already covers "see records in this country".
/// - **`GeoMapTopLists` pure-core** computes both leaderboards
///   from the records snapshot. Lives next to `GeoMapStats`;
///   recomputed on every body re-eval the same way (cost is
///   negligible for realistic histories).
///
/// What's deliberately deferred
/// ----------------------------
///
/// - **Drink-type breakdown / FX-aware spend / narrative
///   insights** — Charts tab handles drink analytics; the
///   future Home insights surface (see `home-insights` debt
///   in `phase-status.md`) covers rating-based stories. The
///   GeoStats sheet stays compact and geo-only.
/// - **City drill-down** — there is no `CityDetailSheet`;
///   city rows are read-only data.
/// - **Per-noun plural correctness for the hero phrase at
///   exact-1 counts** — the v1 phrase uses genitive Russian /
///   plain English plural; correct for ≥2 and tolerable at 1.
///   Tracked in the `home-insights` polish window.
/// - **C65** — Floating Add-coffee CTA, mode-switcher pill
///   replacement, empty-state promo card, E3 long-press →
///   "Add coffee here".
/// - **Search** — own future C-checkpoint after C65 ships.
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

    /// "Recentre to visited countries" trigger for Countries mode
    /// (C64 polish v2 — Q6). Mirrors `recenterTrigger` for Pins:
    /// each increment requests `CountriesMapView` to re-fit its
    /// camera to the visited-countries bounding rect (now powered
    /// by `AntimeridianFit` so Russia displays in full). Action-bar
    /// for Countries mode is intentionally *only* this button —
    /// no map-style toggle (Countries forces a flat heatmap-friendly
    /// style) and no centre-on-me (Countries' lens is "where you've
    /// been", not "where you are").
    @State private var recenterCountriesTrigger: Int = 0

    /// Drives the AddRecord sheet presented from the country
    /// detail sheet's CTA. `nil` ⇒ no sheet. Same lazy-build
    /// pattern Calendar uses (`addRecordViewModel` lives on
    /// the view, not the VM, so the draft seed is captured at
    /// tap time).
    @State private var addRecordViewModel: AddRecordViewModel?

    /// Local "is the Pins map view still mounting" flag (C64
    /// polish v3 — Q1).
    ///
    /// `viewModel.isLoading` covers the **first** records-stream
    /// snapshot only — once the stream lights up, isLoading flips
    /// to `false` for the rest of the session. But `LocationsMapView`
    /// is an `MKMapView`-backed `UIViewRepresentable` that takes
    /// ~150–300 ms to allocate its renderer, fetch base tiles, and
    /// draw the first frame **every time it re-mounts** — including
    /// when the user toggles Countries → Pins mid-session. The user
    /// reported that exact flicker: blank white → base map → pins
    /// pop in.
    ///
    /// We can't query MapKit "first frame ready" cleanly through
    /// `UIViewRepresentable`, so we do the next-best thing — show
    /// the loader for a fixed short window after every Pins mode
    /// activation. 280 ms covers the empirical mount time on iPhone
    /// 16 Pro / Pro Max (slightly under the slowest end of the
    /// observed range), while staying short enough not to feel
    /// gratuitous when the mount is fast.
    @State private var isPinsModeMounting: Bool = false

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
            // map but below modal sheets.
            //
            // C64 polish v2 — Q4: pill is **always visible**, even
            // when both counters are 0. Showing "0 · 0" is honest
            // and keeps the entry-point to the GeoStats sheet
            // discoverable; the sheet itself shows a friendly
            // empty-state copy when there are no records to
            // aggregate.
            VStack(spacing: 0) {
                StatsOverlayPill(stats: viewModel.stats) {
                    viewModel.presentStatsSheet()
                }
                .padding(.top, AppSpacing.sm)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .top)

            // Bottom chrome — mode switcher always; mode-specific
            // action bar below it.
            //
            // - **Locations**: full bar (map-style toggle ·
            //   centre-on-me · fit-all-pins). All three are
            //   relevant to the pin-on-map browsing model.
            // - **Countries** (C64 polish v2 — Q6): only a single
            //   "fit visited countries" `scope` button.
            //   Map-style is irrelevant (Countries pins itself to
            //   `.flat` for the heatmap to read), centre-on-me
            //   doesn't fit the "where you've been" lens.
            VStack {
                Spacer(minLength: 0)
                VStack(spacing: AppSpacing.sm) {
                    modeSwitcher
                    switch viewModel.selectedMode {
                    case .locations:
                        bottomActionBar
                    case .countries:
                        bottomActionBarCountries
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
        // Pins-mode mounting flicker mitigation (C64 polish v3 — Q1).
        // Re-arm on every entry into Pins mode (cold tab open and
        // mode switch). 280 ms covers the empirical MapKit mount.
        .onAppear {
            if viewModel.selectedMode == .locations {
                triggerPinsMountingLoader()
            }
        }
        .onChange(of: viewModel.selectedMode) { _, new in
            if new == .locations {
                triggerPinsMountingLoader()
            }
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
        // C64 (+ polish v1): unified `GeoStatsSheet` (`.medium`).
        // Triggered by the `StatsOverlayPill` tap. After the
        // polish-v1 retune the country-row drill-down was removed
        // — leaderboard rows are pure-info, so no
        // `presentCountryFromStats` bounce is needed and the only
        // callback the sheet needs is `onClose`.
        .sheet(isPresented: $viewModel.isStatsSheetPresented) {
            GeoStatsSheet(
                stats: viewModel.stats,
                topLists: viewModel.topLists,
                onClose: { viewModel.dismissStatsSheet() }
            )
        }
    }

    // MARK: - Pins mounting loader

    /// Flicks the local mounting flag on for ~280 ms — duration
    /// of the observed `MKMapView` first-frame draw on iPhone-class
    /// hardware. Called on every entry into Pins mode (initial
    /// appear when default mode is Pins, and any Countries → Pins
    /// toggle). The view's overlay tied to this flag covers the
    /// "blank white" flicker until MapKit has tiles + pins on
    /// screen.
    private func triggerPinsMountingLoader() {
        isPinsModeMounting = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(280))
            isPinsModeMounting = false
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
            // C64 polish v3 — Q1: real loader for Pins mode in
            // **two** scenarios:
            //   1. First records-stream snapshot still hydrating
            //      (`viewModel.isLoading`).
            //   2. The Pins `MKMapView` is freshly mounted (cold
            //      app launch *or* mode switch back to Pins from
            //      Countries) — `isPinsModeMounting` is set true
            //      for ~280 ms after every entry into Pins mode.
            // Together these eliminate the "blank white → base map
            // → pins pop in" flicker the user reported.
            .overlay {
                if viewModel.isLoading || isPinsModeMounting {
                    mapLoadingOverlay(messageKey: "geoMap.locations.loading")
                }
            }
        case .countries:
            CountriesMapView(
                aggregates: viewModel.countryAggregates,
                repository: countryGeometryRepository,
                recenterTrigger: recenterCountriesTrigger,
                onCountryTap: { iso in
                    viewModel.presentCountry(iso: iso)
                }
            )
        }
    }

    /// Shared loading overlay for the Locations mode (Q7).
    /// Visually identical to `CountriesMapView.loadingOverlay` so
    /// switching modes during a cold start doesn't surface two
    /// different "loading" looks.
    private func mapLoadingOverlay(messageKey: LocalizedStringKey) -> some View {
        VStack(spacing: AppSpacing.sm) {
            ProgressView()
                .tint(Color.app.brandPrimary)
            Text(messageKey)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .background(.ultraThinMaterial, in: AppShape.lg)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(messageKey)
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

    /// Countries-mode action bar (C64 polish v2 — Q6). One button:
    /// "fit visited countries" — same `scope` glyph as the
    /// Locations equivalent so the affordance reads as "centre
    /// the map on what's relevant" regardless of mode. Right-
    /// aligned to mirror the Locations bar's "camera tools live
    /// on the right" rule.
    private var bottomActionBarCountries: some View {
        HStack(spacing: AppSpacing.md) {
            Spacer()
            fitVisitedCountriesButton
        }
    }

    private var fitVisitedCountriesButton: some View {
        roundButton(
            symbolName: "scope",
            accessibilityKey: "geoMap.actions.fitVisited.a11y",
            isEnabled: !viewModel.countryAggregates.isEmpty
        ) {
            recenterCountriesTrigger &+= 1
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

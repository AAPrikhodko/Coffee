import SwiftUI
import TipKit

/// Root view of the GeoMap tab (C59 → C60 → C60 polish v1 → C61 → C62 → C63 → C64 → C64 polish v1 → v2 → v3 → v3.1 → v3.2 → C65a → C65b).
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
/// - **C65c** — `AddRecordPrefill` value-type + E3 long-press
///   on map + country prefill from CountryDetailSheet CTA
///   (closes the `GeoMap country prefill в AddRecord` debt by
///   sharing one mechanism between the two pre-position flows).
/// - **Search** — own future C-checkpoint after C65 ships.
/// - **D36 empty-state promo card** — explicitly **dropped**
///   in C65 kickoff. Empty-state copy already lives inside
///   `GeoStatsSheet` (C64 polish v3); a second always-on
///   promo card over the map would crowd a surface the user
///   wants to stay map-first.
///
/// **C65a:**
/// - **`GeoMapModeSwitcherPill`** — Apple Wallet / iOS Maps-style
///   icon-only capsule with two chips (Pins · Countries) and a
///   `matchedGeometryEffect` brand-tinted highlight that slides
///   between active selections. Replaces the C61 placeholder
///   `Picker(.segmented)`. Light haptic on toggle (no haptic
///   when re-tapping the active chip). `.snappy(0.22)` —
///   matches the GeoStats tile-toggle so both surfaces feel
///   like one product.
///
/// **C65b (current):**
/// - **Floating Add coffee CTA** (D37) — primary 56×56pt
///   brand-tinted circle with a white `plus` glyph, anchored
///   **top-trailing**, sharing the top zone with
///   `StatsOverlayPill` (which sits top-centre). The pill is
///   ~200pt wide centred, the FAB is 56pt at the trailing edge
///   with `AppSpacing.md` inset — they don't overlap
///   horizontally even at long-locale / large-Dynamic-Type
///   widths. Both share the same `.padding(.top, AppSpacing.sm)`
///   so the FAB's top edge aligns with the pill's; the FAB
///   just hangs ~24pt below it, which reads as an intentional
///   "primary action sits in the corner" placement (Apple
///   Photos / Notes "compose" pattern) and clears the entire
///   bottom chrome strip for the mode switcher + secondary
///   action bar. **Pins mode only**: Countries has its own
///   "Add coffee in {Country}" flow via `CountryDetailSheet`.
///   `medium` haptic on tap (heavier than the `light` haptic
///   the secondary `roundButton` controls use — reinforces the
///   "primary CTA" hierarchy). Solid brand fill (not
///   `.ultraThinMaterial`) so the button reads the same on
///   light and dark map styles without a material-blur
///   dependency. Asymmetric transition on mode switch (scale
///   + fade insertion, fade-only removal) so the FAB doesn't
///   pop awkwardly when leaving Countries.
/// - **`presentAddRecord()` smart delay** — when called from
///   the country sheet's CTA (`selectedCountry != nil`) it
///   waits 350 ms for the system sheet-dismissal animation;
///   when called from the floating CTA (no sheet open) the
///   delay is skipped and AddRecord opens on the next runloop
///   turn.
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

    /// C62 / C65b / C65c: factory for the AddRecord sheet that the
    /// GeoMap tab presents from any of three entry points
    /// (country-detail CTA, floating Add CTA in Pins mode, E3
    /// long-press → "Add coffee here"). Built in `RootView` so it
    /// can capture `homeViewModel.makeAddRecordViewModel(...)` with
    /// the shared `services` bundle — same shape `MainTabView`
    /// uses for `makeCalendarAddRecord`.
    ///
    /// **`AddRecordPrefill?` argument** (C65c) — `nil` ⇒
    /// profile-country fallback; non-`nil` ⇒ override the
    /// AddRecord VM's `fallbackCoordinates` so the embedded
    /// detail-map opens centred on the long-pressed point or the
    /// tapped country bbox-centre. The prefill does **not** seed
    /// `draft.place` — the user still picks their actual place
    /// via the existing map flow.
    private let makeAddRecord: @MainActor (AddRecordPrefill?) -> AddRecordViewModel

    /// C101b: opens the AddRecord form in edit mode for a record the
    /// user is looking at. Optional so previews can render without an
    /// AddRecord dependency graph.
    private let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?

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

    /// "Back to my country" trigger for the My country mode (C117).
    @State private var recenterMyCountryTrigger: Int = 0

    /// Polygon of the home country for the My country mask. Keyed by
    /// `loadedHomeCountryCode` so the map mounts only once the lookup for
    /// the current country has finished (a country missing from Natural
    /// Earth 110m resolves to `nil` and the map falls back to cities).
    @State private var homeCountryGeometry: CountryGeometry?
    @State private var loadedHomeCountryCode: String?

    /// From `UserProfile.countryCode`; pushed into the VM, which owns the
    /// fallback chain.
    private let profileCountryCode: String

    /// Drives the AddRecord sheet presented from the country
    /// detail sheet's CTA. `nil` ⇒ no sheet. Same lazy-build
    /// pattern Calendar uses (`addRecordViewModel` lives on
    /// the view, not the VM, so the draft seed is captured at
    /// tap time).
    @State private var addRecordViewModel: AddRecordViewModel?

    @State private var isSharingMap = false
    @Environment(\.shareCardSource) private var shareCardSource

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

    /// E3 long-press preview state (C65c). `nil` ⇒ no preview /
    /// no confirmation sheet. Set by the `LocationsMapView`
    /// long-press callback — the parent owns the state so both
    /// the on-map preview marker and the SwiftUI confirmation
    /// sheet stay in lock-step (clearing the state removes the
    /// pin and dismisses the sheet atomically).
    ///
    /// `Identifiable` wrapping is achieved via the local
    /// `LongPressPreview` value-type (UUID id) so SwiftUI's
    /// `.sheet(item:)` recognises a fresh long-press as a new
    /// presentation rather than reusing a stale binding.
    @State private var longPressPreview: LongPressPreview?

    /// C114: stats → modes → add here, one popover at a time.
    @State private var tipGroup = TipGroup.map(generation: TipsCenter.shared.generation)

    public init(
        viewModel: GeoMapTabViewModel,
        appCatalogs: AppCatalogs,
        countryGeometryRepository: any CountryGeometryRepository,
        profileCountryCode: String = "",
        makeAddRecord: @escaping @MainActor (AddRecordPrefill?) -> AddRecordViewModel,
        makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)? = nil
    ) {
        self._viewModel = State(initialValue: viewModel)
        self.appCatalogs = appCatalogs
        self.countryGeometryRepository = countryGeometryRepository
        self.profileCountryCode = profileCountryCode
        self.makeAddRecord = makeAddRecord
        self.makeEditRecord = makeEditRecord
    }

    public var body: some View {
        ZStack {
            mapContent
                .ignoresSafeArea()

            // Top chrome — `StatsOverlayPill` (C63, centred) +
            // floating Add CTA (C65b, top-trailing, Pins only).
            //
            // - **Geo Stats pill**: always visible, even when both
            //   counters are 0 — keeps the entry-point to the
            //   GeoStats sheet discoverable; the sheet shows a
            //   friendly empty-state copy when records are empty
            //   (C64 polish v2 — Q4).
            // - **Floating Add CTA** (C65b — D37): primary 56pt
            //   brand-tinted circle with a `plus` glyph, anchored
            //   top-trailing. Pill is centred horizontally and
            //   ~200pt wide; FAB is 56pt with `AppSpacing.md`
            //   trailing inset — they share the top edge but
            //   don't overlap. Pins mode only.
            VStack(spacing: 0) {
                ZStack {
                    if viewModel.selectedMode == .myCountry {
                        HStack {
                            Spacer(minLength: 0)
                            if !viewModel.citySummary.cities.isEmpty {
                                MyCountryPill(summary: viewModel.citySummary) {
                                    viewModel.presentCityList()
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    } else {
                        HStack {
                            Spacer(minLength: 0)
                            StatsOverlayPill(stats: viewModel.stats) {
                                viewModel.presentStatsSheet()
                            }
                            .coffeeTip(tipGroup.currentTip as? MapStatsTip, arrowEdge: .top)
                            Spacer(minLength: 0)
                        }
                    }
                    if viewModel.selectedMode != .countries {
                        HStack {
                            Spacer(minLength: 0)
                            floatingAddCoffeeButton
                                .coffeeTip(tipGroup.currentTip as? MapAddHereTip, arrowEdge: .top)
                        }
                        .padding(.trailing, AppSpacing.md)
                        .transition(
                            .asymmetric(
                                insertion: .scale(scale: 0.6).combined(with: .opacity),
                                removal: .opacity
                            )
                        )
                    }
                }
                .padding(.top, AppSpacing.sm)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .animation(.snappy(duration: 0.22), value: viewModel.selectedMode)

            // Bottom chrome — mode switcher above mode-specific
            // action bar.
            //
            // - **Mode switcher** (C65a — D29): icon-only capsule
            //   pill, centred.
            // - **Locations action bar**: full bar (map-style
            //   toggle · centre-on-me · fit-all-pins). All three
            //   are relevant to the pin-on-map browsing model.
            // - **Countries action bar** (C64 polish v2 — Q6):
            //   only a single "fit visited countries" `scope`
            //   button. Map-style is irrelevant (Countries pins
            //   itself to `.flat` for the heatmap to read),
            //   centre-on-me doesn't fit the "where you've been"
            //   lens.
            VStack {
                Spacer(minLength: 0)
                VStack(spacing: AppSpacing.sm) {
                    modeSwitcher
                    switch viewModel.selectedMode {
                    case .locations:
                        bottomActionBar
                    case .myCountry:
                        bottomActionBarMyCountry
                    case .countries:
                        bottomActionBarCountries
                    }
                }
                .padding(.horizontal, AppSpacing.md)
                .padding(.bottom, AppSpacing.md)
            }
            .animation(.snappy(duration: 0.22), value: viewModel.selectedMode)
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
        .onChange(of: profileCountryCode, initial: true) { _, code in
            viewModel.updateProfileCountryCode(code)
        }
        .task(id: viewModel.homeCountryCode) {
            await loadHomeCountryGeometry()
        }
        .onChange(of: TipsCenter.shared.generation) { _, generation in
            tipGroup = .map(generation: generation)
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
                customDrinkSizes: viewModel.customDrinkSizes,
                onDelete: { record in
                    await viewModel.deleteRecord(record)
                },
                makeEditRecord: makeEditRecord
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
                customDrinkSizes: viewModel.customDrinkSizes,
                cityLabel: { viewModel.cityLabel(for: $0) },
                onDelete: { record in
                    await viewModel.deleteRecord(record)
                },
                onAddCoffee: {
                    presentAddRecordForSelectedCountry()
                },
                makeEditRecord: makeEditRecord
            )
        }
        // C118: city sheet (circle tap) and the cities list (pill tap).
        .sheet(item: $viewModel.selectedCity) { selection in
            CityDetailSheet(
                cityID: selection.id,
                viewModel: viewModel,
                catalogs: appCatalogs,
                makeEditRecord: makeEditRecord
            )
        }
        .sheet(isPresented: $viewModel.isCityListPresented) {
            MyCountryCitiesSheet(
                viewModel: viewModel,
                catalogs: appCatalogs,
                makeEditRecord: makeEditRecord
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
        .sheet(isPresented: $isSharingMap) {
            ShareMapSheet(
                card: .make(
                    aggregates: viewModel.countryAggregates,
                    cities: viewModel.cityIndex.cities,
                    stats: viewModel.stats
                ),
                geometryRepository: countryGeometryRepository,
                personName: shareCardSource.personName,
                personPhotoURL: shareCardSource.personPhotoURL
            )
        }
        // C65c — E3 long-press confirmation sheet. Half-detent
        // sits over the map without obscuring the dropped preview
        // pin (`presentationBackgroundInteraction(.enabled(...))`
        // keeps the underlying map pannable while the sheet is up,
        // mirroring Apple Maps "Marked Location"). Drag-down
        // dismiss = cancel = clear preview. Add coffee = forward
        // the captured coordinate as `AddRecordPrefill`.
        .sheet(item: $longPressPreview) { preview in
            AddCoffeeHerePreviewSheet(
                coordinate: preview.coordinate,
                onCancel: { longPressPreview = nil },
                onConfirm: {
                    presentAddRecord(
                        prefill: AddRecordPrefill(coordinates: preview.coordinate)
                    )
                }
            )
            .presentationDetents([.height(280)])
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(.enabled(upThrough: .height(280)))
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

    /// Opens the AddRecord sheet from any of three entry points:
    ///
    /// 1. **Country detail sheet → "Add coffee in {Country}" CTA**
    ///    (C62). The country sheet is open; we dismiss it first
    ///    and wait for the system sheet-dismissal animation to
    ///    settle before binding `addRecordViewModel`. The brief
    ///    delay avoids the SwiftUI quirk where rebinding
    ///    `.sheet(item:)` while another sheet is mid-dismiss can
    ///    cause the new sheet to flash in late or not at all on
    ///    some iOS versions.
    ///
    /// 2. **Floating Add coffee CTA in Pins mode** (C65b — D37).
    ///    No sheet is open at tap time, so the 350 ms sleep is
    ///    skipped — AddRecord opens immediately on the next
    ///    runloop turn.
    ///
    /// 3. **E3 long-press → "Add coffee here"** (C65c). The
    ///    long-press confirmation sheet is open; we clear it,
    ///    apply the same 350 ms dismissal delay, and pass the
    ///    long-pressed coordinate as `prefill.coordinates` so the
    ///    AddRecord embedded detail-map opens centred on the
    ///    exact press point.
    ///
    /// Detection of "must wait for sheet to dismiss" looks at
    /// both `viewModel.selectedCountry` (Countries CTA) and
    /// `longPressPreview` (E3) — either active sheet triggers the
    /// settle delay so the new presentation never collides with
    /// a mid-dismiss animation.
    private func presentAddRecord(prefill: AddRecordPrefill? = nil) {
        let isAnotherSheetOpen = (viewModel.selectedCountry != nil) || (longPressPreview != nil)
        viewModel.selectedCountry = nil
        longPressPreview = nil
        Task { @MainActor in
            if isAnotherSheetOpen {
                try? await Task.sleep(for: .milliseconds(350))
            }
            addRecordViewModel = makeAddRecord(prefill)
        }
    }

    /// C65c — D-C62.7. Country-CTA wrapper around
    /// `presentAddRecord(prefill:)`. Resolves the tapped
    /// country's `CountryGeometry` (cached after the first
    /// Countries-mode mount), computes the bbox-centre of its
    /// largest ring via `CountryCentroid.boundingBoxCenter(of:)`,
    /// and hands the coordinate to AddRecord as a prefill.
    ///
    /// Failure modes (geometry not yet loaded, malformed input)
    /// gracefully fall back to `prefill = nil` ⇒ profile-country
    /// fallback. The user can always pan the map manually, so
    /// "no prefill" is a valid degraded state, not an error.
    private func presentAddRecordForSelectedCountry() {
        presentAddRecord(inCountry: viewModel.selectedCountry?.iso)
    }

    /// C118.2: also the floating "+" in My country mode, so the form opens
    /// on the home country instead of wherever the GPS happens to be.
    private func presentAddRecord(inCountry iso: String?) {
        Task { @MainActor in
            // C100a.1: capital lookup is the **primary** source for
            // the prefill camera anchor — bbox-centre lands in
            // ocean / unpopulated regions for elongated or
            // antimeridian-spanning countries (Sweden, Chile,
            // Russia, USA + Aleutians). The capital table covers
            // ~200 countries; for any ISO not in the table we fall
            // back to the old bbox algorithm so the CTA still works
            // for future Natural Earth additions.
            let normalisedISO = iso?.uppercased()
            let capital: CountryCapitalCoords.Capital? = normalisedISO
                .flatMap { CountryCapitalCoords.capital(for: $0) }

            let coordinates: Location.Coordinates? = await {
                if let capital { return capital.coordinates }
                guard let iso else { return nil }
                let geometries = (try? await countryGeometryRepository.loadAll()) ?? []
                guard let geometry = geometries.first(where: { $0.id == iso.uppercased() }) else {
                    return nil
                }
                return CountryCentroid.boundingBoxCenter(of: geometry)
            }()

            let currencyCode = normalisedISO
                .flatMap { CurrencyCatalog.currency(forCountry: $0)?.code }

            // C100a.1: seed `draft.place` with the capital so the
            // embedded preview opens with an address card ("Stockholm,
            // Sweden") instead of an empty water tile. The user can
            // still tap the map to pick a different place — the seed
            // is the default, not a permanent commitment. Address
            // string composes capital + localised country name via
            // `Locale.current.localizedString(forRegionCode:)`, the
            // same idiom used by `CountryDetailSheet.subtitle`.
            let place: Location.Place? = {
                guard let normalisedISO, let capital, let coordinates else { return nil }
                let countryName = Locale.current.localizedString(
                    forRegionCode: normalisedISO
                ) ?? normalisedISO
                return Location.Place(
                    name: capital.name,
                    coordinates: coordinates,
                    address: "\(capital.name), \(countryName)",
                    cityName: capital.name,
                    countryCode: normalisedISO,
                    placeTypeID: AddRecordPOIPlaceTypeMapper.fallbackPlaceTypeID
                )
            }()

            presentAddRecord(
                prefill: AddRecordPrefill(
                    coordinates: coordinates,
                    countryCode: normalisedISO,
                    currencyCode: currencyCode,
                    place: place
                )
            )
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
                previewLongPressCoordinate: longPressPreview?.coordinate,
                onPresentRecord: { id in
                    viewModel.presentRecord(byID: id)
                },
                onPresentClusterRecords: { ids in
                    viewModel.presentRecords(byIDs: ids)
                },
                onLongPressEmptyMap: { coordinate in
                    longPressPreview = LongPressPreview(coordinate: coordinate)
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
        case .myCountry:
            myCountryContent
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

    // MARK: - My country (C117)

    @ViewBuilder
    private var myCountryContent: some View {
        let code = viewModel.homeCountryCode
        if !viewModel.isLoading, loadedHomeCountryCode == code {
            MyCountryMapView(
                geometry: homeCountryGeometry,
                fallbackCenter: code.flatMap { CountryCapitalCoords.capital(for: $0)?.coordinates },
                cities: viewModel.citySummary.cities,
                recenterTrigger: recenterMyCountryTrigger,
                onCityTap: { id in viewModel.presentCity(id: id) }
            )
            .id(code)
            .overlay {
                if viewModel.citySummary.cities.isEmpty {
                    myCountryEmptyCard
                }
            }
        } else {
            Color.app.background
                .overlay { mapLoadingOverlay(messageKey: "geoMap.countries.loading") }
        }
    }

    /// Shown over the faded map until the first city appears; the
    /// floating "+" right above it is the way forward.
    private var myCountryEmptyCard: some View {
        VStack(spacing: AppSpacing.xs) {
            Image(systemName: "building.2")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.bottom, AppSpacing.xs)
            Text("geoMap.myCountry.empty.title")
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)
            Text("geoMap.myCountry.empty.message")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, AppSpacing.xl)
        .padding(.vertical, AppSpacing.lg)
        .frame(maxWidth: 300)
        .background(.ultraThinMaterial, in: AppShape.lg)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }

    private func loadHomeCountryGeometry() async {
        let code = viewModel.homeCountryCode
        guard let code else {
            homeCountryGeometry = nil
            loadedHomeCountryCode = nil
            return
        }
        let geometries = (try? await countryGeometryRepository.loadAll()) ?? []
        guard !Task.isCancelled else { return }
        homeCountryGeometry = geometries.first { $0.id == code }
        loadedHomeCountryCode = code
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

    // MARK: - Mode switcher (C65a — Apple Maps-style pill, D29)

    /// Floating mode-switcher pill. Wrapped in HStack+Spacers so the
    /// pill **hugs its content** (intrinsic width, ~120pt for two
    /// icon chips) instead of stretching across the safe area like
    /// the C61 placeholder `Picker(.segmented)` did. Centred
    /// horizontally; bottom-stack ancestor handles vertical
    /// position above the action-bar row.
    private var modeSwitcher: some View {
        HStack {
            Spacer(minLength: 0)
            GeoMapModeSwitcherPill(
                selectedMode: viewModel.selectedMode,
                onChange: { viewModel.setMode($0) }
            )
            .coffeeTip(tipGroup.currentTip as? MapModesTip, arrowEdge: .bottom)
            Spacer(minLength: 0)
        }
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
            shareMapButton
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

    // MARK: - Floating Add coffee CTA (C65b — D37)

    /// Primary 56×56pt brand-tinted circle with a white `plus`
    /// glyph. Right-aligned, sits above the mode switcher pill
    /// in Pins mode only. Apple Maps' "Directions" CTA pattern:
    /// solid brand fill (not translucent material) so the user
    /// reads it as a *primary* action distinct from the
    /// utility-grey `roundButton` controls in the action bar.
    ///
    /// Why 56pt and not 48pt
    /// ---------------------
    ///
    /// 48pt is our secondary `roundButton` size (map style /
    /// centre-on-me / fit-all). Bumping the primary CTA to 56pt
    /// (Apple HIG floating-action button) gives the user an
    /// unambiguous "this is the main thing on this screen"
    /// affordance even when 5–6 controls live nearby. The
    /// difference is small in pixels but large in visual
    /// hierarchy.
    ///
    /// Why solid brand fill (not `.ultraThinMaterial`)
    /// -----------------------------------------------
    ///
    /// All other floating chrome on the GeoMap tab uses
    /// translucent material so it doesn't fight the map for
    /// attention — but a primary CTA needs to *win* a
    /// glance-test against the map. A solid `brandPrimary`
    /// circle with a white glyph reads the same on a tundra
    /// (white-ish) map and a hybrid (dark) map, with no
    /// material-blur dependency. `medium` haptic on tap (the
    /// other map controls use `light`) reinforces the "primary"
    /// hierarchy.
    ///
    /// No reactive hide-when-sheet-is-open
    /// ------------------------------------
    ///
    /// iOS sheets present on top of the map and visually cover
    /// the FAB anyway. Apple Maps itself keeps its compass /
    /// 3D / location buttons visible behind half-detent sheets;
    /// we follow the same convention. Adding reactive hide
    /// logic for `recordsSheetSelection` / `selectedCountry` /
    /// `isStatsSheetPresented` would be busywork without UX
    /// benefit. The button only disappears when the user
    /// switches *out* of Pins mode (Countries has its own
    /// per-country CTA flow).
    private var floatingAddCoffeeButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if viewModel.selectedMode == .myCountry, let home = viewModel.homeCountryCode {
                presentAddRecord(inCountry: home)
            } else {
                presentAddRecord()
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Color.app.brandPrimary, in: Circle())
                .shadow(color: .black.opacity(0.20), radius: 6, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("geoMap.actions.addCoffee.a11y")
        .accessibilityHint("geoMap.actions.addCoffee.a11y.hint")
        .accessibilityAddTraits(.isButton)
    }

    /// Countries-mode action bar (C64 polish v2 — Q6). One button:
    /// "fit visited countries" — same `scope` glyph as the
    /// Locations equivalent so the affordance reads as "centre
    /// the map on what's relevant" regardless of mode. Right-
    /// aligned to mirror the Locations bar's "camera tools live
    /// on the right" rule.
    private var bottomActionBarCountries: some View {
        HStack(spacing: AppSpacing.md) {
            shareMapButton
            Spacer()
            fitVisitedCountriesButton
        }
    }

    /// "My world in coffee" as a picture. Nothing to show on an empty map.
    private var shareMapButton: some View {
        roundButton(
            symbolName: AppIcon.share.rawValue,
            accessibilityKey: "share.card.a11y",
            isEnabled: !viewModel.countryAggregates.isEmpty
        ) {
            isSharingMap = true
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .accessibilityIdentifier("geoMap.share")
    }

    private var bottomActionBarMyCountry: some View {
        HStack(spacing: AppSpacing.md) {
            Spacer()
            roundButton(
                symbolName: "scope",
                accessibilityKey: "geoMap.actions.fitMyCountry.a11y",
                isEnabled: true
            ) {
                recenterMyCountryTrigger &+= 1
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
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

    /// Thin wrapper over the shared `MapFloatingButton` atom that
    /// attaches this tab's localized accessibility label. The visual
    /// definition moved into the design system in C100c — previously
    /// this file and `LocationDetailMapView` each carried a private
    /// copy, and retuning one of them silently desynced the other.
    private func roundButton(
        symbolName: String,
        accessibilityKey: LocalizedStringKey,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        MapFloatingButton(
            symbolName: symbolName,
            isEnabled: isEnabled,
            action: action
        )
        .accessibilityLabel(accessibilityKey)
    }
}

// MARK: - GeoMapModeSwitcherPill (C65a — D29)

/// Apple Wallet / iOS Maps-style two-icon switcher.
///
/// Replaces the C61 placeholder `Picker(.segmented)` over
/// `GeoMapMode`. Visual model:
///
/// ```
/// ┌──────────────────────┐
/// │  ◉ pin    🌍 globe   │   ← .ultraThinMaterial Capsule
/// │  ─────                │      with brand-tinted highlight
/// └──────────────────────┘      under the active chip
/// ```
///
/// - **Icon + label chips** for `GeoMapMode.available` (C117). The
///   "My country" mode is new and has no canonical symbol, so the
///   label carries the meaning; the icon-only version of C65a
///   only worked for Pins vs Globe.
/// - **Active highlight slides** between chips via
///   `matchedGeometryEffect`. Tap on the inactive chip kicks
///   `.snappy(duration: 0.22)` — same easing the GeoStats
///   tile-toggle animation uses, so the two surfaces feel like
///   parts of the same product.
/// - **`.ultraThinMaterial` Capsule** background with a hairline
///   `borderSubtle` stroke + soft shadow, identical look-and-feel
///   to `StatsOverlayPill` so the two floating surfaces read as
///   one visual family.
/// - **Light haptic** on every successful toggle (no haptic when
///   tapping the already-active chip — feels like a no-op then).
///
/// Why a separate `View` (not inlined into `GeoMapTabView`)
/// --------------------------------------------------------
///
/// `matchedGeometryEffect` requires a `@Namespace` that lives
/// inside the parent of the two animated views. Hosting the
/// namespace in `GeoMapTabView` would re-create it on every
/// `body` re-eval (struct-init pattern); SwiftUI would then drop
/// the slide animation. Owning the namespace inside this small
/// `@State`-less `View` keeps the namespace stable across parent
/// re-renders.
///
/// VoiceOver
/// ---------
///
/// Container exposes the `geoMap.mode.switcher.a11y` group
/// label; each chip contributes its mode label
/// (`geoMap.mode.locations` / `geoMap.mode.countries`) and the
/// `.isSelected` trait when active — the standard tab-bar /
/// segmented-control accessibility model.
private struct GeoMapModeSwitcherPill: View {

    let selectedMode: GeoMapMode
    let onChange: (GeoMapMode) -> Void

    @Namespace private var pillNamespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(GeoMapMode.available) { mode in
                chip(for: mode)
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color.app.borderSubtle.opacity(0.6), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.10), radius: 4, x: 0, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("geoMap.mode.switcher.a11y")
    }

    @ViewBuilder
    private func chip(for mode: GeoMapMode) -> some View {
        let isActive = (selectedMode == mode)
        Button {
            guard !isActive else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.snappy(duration: 0.22)) {
                onChange(mode)
            }
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: mode.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                Text(LocalizedStringKey(mode.localizationKey))
                    .font(.app.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(
                isActive ? Color.app.brandPrimary : Color.app.textSecondary
            )
            .padding(.horizontal, AppSpacing.md)
            .frame(minHeight: 36)
            .contentShape(Capsule())
                .background {
                    if isActive {
                        Capsule(style: .continuous)
                            .fill(Color.app.brandPrimary.opacity(0.18))
                            .matchedGeometryEffect(id: "activePill", in: pillNamespace)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

// MARK: - Long-press preview value-type (C65c — E3)

/// Identifiable wrapper around a long-pressed coordinate so
/// SwiftUI's `.sheet(item:)` can drive the "Add coffee here?"
/// confirmation. The fresh `UUID` per long-press means re-pressing
/// while the sheet is already up dismisses-and-re-presents (which
/// is what the user expects: the new pin lands at the new spot,
/// not the old one).
struct LongPressPreview: Identifiable, Equatable {
    let id = UUID()
    let coordinate: Location.Coordinates
}

// MARK: - AddCoffeeHerePreviewSheet (C65c — E3)

/// Apple Maps "Marked Location"-style confirmation sheet for the
/// long-press → "Add coffee here" flow.
///
/// Layout
/// ------
///
/// - Brand-tinted `mappin.and.ellipse` icon header (matches the
///   on-map preview marker so the user reads the two as the same
///   affordance).
/// - Localised title + subtitle copy.
/// - Coordinate readout in compact monospaced digits — the user
///   can sanity-check they pressed the right spot before
///   confirming. Uses the standard "lat, lon to 4 decimals"
///   format (~11 m precision) which is enough to disambiguate
///   adjacent café blocks without leaking unnecessary GPS noise
///   into the UI.
/// - **Primary** "Add coffee" button + **tertiary** "Cancel"
///   below it (Apple HIG vertical CTA stack — primary on top so
///   thumb-reach is consistent with iOS sheet conventions).
///
/// The sheet itself is non-scrolling and laid out around a
/// fixed `presentationDetents([.height(280)])`, so the layout
/// stays stable under Dynamic Type up to xxLarge — beyond that
/// the title scales while the buttons keep their min-height
/// (handled by `AppButton`).
private struct AddCoffeeHerePreviewSheet: View {

    let coordinate: Location.Coordinates
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: AppSpacing.lg) {
            VStack(spacing: AppSpacing.xs) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
                    .padding(.bottom, AppSpacing.xs)

                Text("geoMap.longPress.title")
                    .font(.app.title3)
                    .foregroundStyle(Color.app.textPrimary)
                    .multilineTextAlignment(.center)

                Text(coordinateReadout)
                    .font(.app.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textSecondary)
            }
            .padding(.top, AppSpacing.lg)

            VStack(spacing: AppSpacing.sm) {
                AppButton(
                    "geoMap.longPress.confirm",
                    variant: .primary,
                    size: .medium,
                    action: onConfirm
                )
                AppButton(
                    "common.cancel",
                    variant: .tertiary,
                    size: .medium,
                    action: onCancel
                )
            }
            .padding(.horizontal, AppSpacing.md)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .background(Color.app.sheetBackground.ignoresSafeArea())
    }

    /// Compact "lat, lon" readout, both clamped to 4 decimal
    /// places (~11 m precision at the equator). 4 dp is the
    /// classic Apple Maps "Mark My Location" drop-down format —
    /// precise enough to identify a city block, loose enough not
    /// to feel like the UI is leaking raw GPS noise.
    private var coordinateReadout: String {
        let lat = coordinate.latitude
        let lon = coordinate.longitude
        return String(format: "%.4f, %.4f", lat, lon)
    }
}

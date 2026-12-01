import Foundation
import Observation

/// View-model for the GeoMap tab (C58 — Phase 6 Domain → Presentation
/// bridge between the live records stream and the C59–C65 UI layers).
///
/// Responsibilities
/// ----------------
///
/// 1. Observe `RecordRepository.observeAll()` and re-derive the four
///    pure-core projections (`pins`, `stats`, `countryAggregates`)
///    on every snapshot. Computed-property reads, not cached
///    properties — same approach `CalendarTabViewModel.daysData`
///    takes; SwiftUI only re-evaluates when `records` actually
///    changes.
/// 2. Own the **map mode** (`selectedMode: GeoMapMode`) and the
///    three sheet selections (record / country / stats) so the
///    GeoMap-tab `body` can drive every navigation surface from
///    one set of bindings.
/// 3. Surface `deleteRecord(_:)` for the swipe action shared by the
///    pin-tap sheet (C60) and the country-tap sheet (C62). Like
///    `ChartsViewModel` / `CalendarTabViewModel` we do **not**
///    optimistically pop the row — the live stream re-publishes
///    once the repo confirms.
/// 4. Provide `recordsForCountry(_:)` so the country-tap sheet
///    (C62) has a stable, deterministic newest-first slice without
///    re-implementing the filter at the view layer.
///
/// What this VM intentionally does *not* do
/// ----------------------------------------
///
/// - **No FX / measure / Money conversion.** The StatsOverlay (C63)
///   and the basic GeoStats sheet (C63) only show counts, cities,
///   countries — none of those need FX. The full GeoStats sheet
///   (C64) will pull `FXSnapshot` itself when it ships, identical
///   to how the Charts hero pulls FX.
/// - **No camera / region state.** Initial zoom-to-fit and pin-tap
///   focus are presentation concerns owned by `LocationsMapView`
///   (C59) and `CountriesMapView` (C61). The VM exposes the data;
///   the UI layer maps it onto a `MapCameraPosition`.
/// - **No country-geometry loading.** That's a one-time
///   `CountryGeometryRepository.loadAll()` call held as `@State`
///   inside `CountriesMapView` (C61) — VM stays focused on records.
/// - **No edit-flow.** Phase 6 ships delete-only swipe (D34
///   call-out → "See record" → swipe), matching the C49 / C55
///   pattern. The cross-tab edit chain is its own future C-checkpoint
///   (see "Edit Record (cross-tab)" debt in `phase-status.md`).
@MainActor
@Observable
public final class GeoMapTabViewModel {

    // MARK: - Dependencies (immutable)

    private let userID: String
    private let recordRepository: any RecordRepository
    private let userDrinkTypeRepository: any UserDrinkTypeRepository
    private let userDrinkSizeRepository: any UserDrinkSizeRepository
    /// Earliest selectable instant for this user. Not used by the
    /// pure-core aggregates today (they take `now` only) but the UI
    /// layer needs it for the empty-state copy ("You've been with us
    /// since {Month Year}") and for guard-railing the pre-filled
    /// AddRecord flow on the country-tap CTA.
    public let registeredAt: Date
    public let calendar: Calendar
    private let clock: @Sendable () -> Date
    /// Last-resort home country for "My country" (C117).
    private let regionCode: String?
    private let cityNameLocalizer: (any CityNameLocalizing)?
    /// Device-language city names shared across tabs (C132).
    private let cityNames: CityNameDirectory?
    /// C98.1 — see `HomeViewModel.onRecordDeleted` for rationale.
    private let onRecordDeleted: (@MainActor () -> Void)?

    // MARK: - Live state

    /// Live snapshot from `observeAll()`. Order is repository-defined;
    /// derived projections sort themselves where it matters (e.g.
    /// `recordsForCountry` returns newest-first).
    public private(set) var records: [Record] = []

    /// Pin projection of `records`. Stored (not computed) — see the
    /// "Why these are stored" note below.
    public private(set) var pins: [GeoMapPin] = []

    /// Overlay roll-up (C63). Stored (not computed) — see the
    /// "Why these are stored" note below.
    public private(set) var stats: GeoMapStats = .empty

    /// Top-N city / country leaderboards used by the unified
    /// `GeoStatsSheet` (C64), city names in the device language.
    public private(set) var topLists: GeoMapTopLists = .empty

    /// Merged cities across all countries (C132).
    public private(set) var cityIndex: CityIndex = .empty

    /// Per-ISO aggregate dictionary used by the heatmap (C61) and
    /// the country-tap sheet (C62). Stored (not computed).
    public private(set) var countryAggregates: [String: GeoMapCountryAggregate] = [:]

    /// Country the "My country" mode shows (C117). `nil` only when the
    /// profile, the records and the device region all fail to name one.
    public private(set) var homeCountryCode: String?

    /// Cities of `homeCountryCode`, names in the device language where
    /// known (C119). Stored for the same reason as the projections above:
    /// the map diffs annotations against it.
    public private(set) var citySummary: GeoMapCitySummary = .empty(countryCode: "")

    /// `citySummary` before translation, names as saved in the records.
    private var storedCitySummary: GeoMapCitySummary = .empty(countryCode: "")
    private var localizedCityNames: [String: String] = [:]
    private var cityNameTask: Task<Void, Never>?

    /// Profile country. Updated through `updateProfileCountryCode(_:)`
    /// so a change in Settings re-targets the map without rebuilding the VM.
    public private(set) var profileCountryCode: String

    // Why these are STORED, not computed (C64 polish v3 — perf fix)
    // -------------------------------------------------------------
    //
    // Polish v2 declared `pins / stats / topLists / countryAggregates`
    // as `var foo { Foo.compute(records: records, now: clock()) }`.
    // SwiftUI re-evaluates the GeoMap-tab `body` on every observable
    // mutation (mode toggle, sheet open / close, pill update, even
    // `presentationDetents` swap), which means each compute fired
    // again **and** returned a brand-new `[String: Aggregate]`
    // dictionary instance.
    //
    // `CountriesMapView`'s `aggregates` parameter is a Dictionary —
    // SwiftUI compares by reference identity for non-Equatable
    // diffing on representable struct inputs. A new instance per
    // body re-eval = "input changed" = the entire 233-country
    // `MapPolygon` tree gets re-created on every tick of the live
    // records stream (and every modal open). MapKit's Metal layer
    // then allocates fresh buffers per ring — the `Exceeded Metal
    // Buffer threshold of 50000 with a count of 767K resources`
    // crash log is exactly that.
    //
    // Storing the projections and updating them once per snapshot in
    // `observeRecords` keeps the dictionary instance stable between
    // snapshots. SwiftUI now sees the parameter as unchanged and
    // skips the polygon re-create. Same instance ⇒ no Metal buffer
    // churn ⇒ no leak.
    //
    // Observation tracking still works: writing to a stored property
    // on an `@Observable` class fires the dependency, so views
    // reading `vm.stats` re-render exactly when the stats *value*
    // changes — and only then.

    /// Live snapshot of the user's custom drink types — same source
    /// `CalendarTabViewModel` reads. Powers callout (C60) /
    /// country-sheet (C62) drink-type labels for `userDefined` IDs
    /// without bouncing through `AppCatalogs`. Updated by an
    /// independent `observe(userID:)` loop so renames land
    /// immediately.
    public private(set) var customDrinkTypes: [UserDrinkType] = []

    /// Live snapshot of the user's custom drink sizes. Read by the
    /// record-detail sheet (C101a) so a user-defined volume survives
    /// into the pin / country sheets, same as on the Calendar tab.
    public private(set) var customDrinkSizes: [UserDrinkSize] = []

    /// `true` until the first `observeAll()` snapshot arrives. The
    /// view shows a skeleton / muted map until the first frame so
    /// the empty-state CTA doesn't blink before populated data.
    public private(set) var isLoading: Bool = true

    /// Top-level banner state. Mirrors
    /// `CalendarTabViewModel.topLevelError` / `ChartsViewModel`'s
    /// pattern. Cleared via `dismissTopLevelError()`.
    public private(set) var topLevelError: GeoMapError?

    // MARK: - Navigation state (sheet drivers)

    /// Currently displayed map mode (Locations vs Countries). Default
    /// is `.locations` because pin-on-map is the single-most-recognised
    /// "where I drank coffee" affordance, even for first-time users
    /// who haven't visited multiple countries yet.
    public var selectedMode: GeoMapMode = .locations

    /// `nil` when no records sheet is open. Set to a wrapper to
    /// drive the unified records bottom sheet (C60 polish v1 —
    /// pin tap → 1 record, cluster GPS-overlap fallback → N
    /// records). Identifiable, so the view binds via
    /// `.sheet(item:)`. The wrapper's id is a fresh `UUID()` per
    /// selection instance so a live-stream re-emit (post-delete
    /// of one cluster member) doesn't cause SwiftUI to re-present
    /// the sheet.
    public var recordsSheetSelection: GeoMapRecordsSelection?

    /// `nil` when no country sheet is open. Set to a wrapper
    /// `CountrySelection(iso: "FR")` to drive the country-tap sheet
    /// (C62). The wrapper makes it `Identifiable` for `.sheet(item:)`.
    public var selectedCountry: CountrySelection?

    /// `true` when the full `GeoStatsSheet` (C64) is presented.
    /// Driven from the StatsOverlay tap (C63).
    public var isStatsSheetPresented: Bool = false

    /// City sheet driver for "My country" (C118).
    public var selectedCity: CitySelection?

    /// Cities list behind the "My country" pill (C118).
    public var isCityListPresented: Bool = false

    // MARK: - Init

    /// - Parameters:
    ///   - userID: Authenticated user. Scopes the custom drink types
    ///     observer.
    ///   - registeredAt: From `UserProfile.createdAt`. Used by the
    ///     UI layer (empty-state copy, AddRecord pre-fill bounds).
    ///   - recordRepository: Source of truth for records.
    ///   - userDrinkTypeRepository: Live source for custom drink
    ///     types — needed by callout / sheet labels.
    ///   - clock: Test seam for `now`-based future-record defence
    ///     in the pure aggregators.
    ///   - calendar: Test seam (calendar-day boundaries for
    ///     `recordsForCountry`).
    public init(
        userID: String,
        registeredAt: Date,
        recordRepository: any RecordRepository,
        userDrinkTypeRepository: any UserDrinkTypeRepository = InMemoryUserDrinkTypeRepository(),
        userDrinkSizeRepository: any UserDrinkSizeRepository = InMemoryUserDrinkSizeRepository(),
        profileCountryCode: String = "",
        regionCode: String? = Locale.current.region?.identifier,
        cityNameLocalizer: (any CityNameLocalizing)? = nil,
        cityNames: CityNameDirectory? = nil,
        clock: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current,
        onRecordDeleted: (@MainActor () -> Void)? = nil
    ) {
        self.userID = userID
        self.registeredAt = registeredAt
        self.recordRepository = recordRepository
        self.userDrinkTypeRepository = userDrinkTypeRepository
        self.userDrinkSizeRepository = userDrinkSizeRepository
        self.profileCountryCode = profileCountryCode
        self.regionCode = regionCode
        self.cityNameLocalizer = cityNameLocalizer
        self.cityNames = cityNames
        self.clock = clock
        self.calendar = calendar
        self.onRecordDeleted = onRecordDeleted
        recomputeCities(now: clock())
        cityNames?.onChange { [weak self] in self?.rebuildCityIndex(now: clock()) }
    }

    // MARK: - Lifecycle

    /// Entry point invoked from `GeoMapTabView.task`. Re-runs each
    /// time SwiftUI re-spawns the host's task (typically every
    /// GeoMap tab re-selection). C90.b: streams are launched on
    /// every cycle so each `.task` re-binds fresh Firestore
    /// listeners after the previous cycle's cancellation; the
    /// previous gate-by-`hasStarted` left the VM permanently
    /// detached after one tab switch round-trip — see
    /// `HomeViewModel.start()` for the full root-cause analysis.
    public func start() async {
        // Same parallel-loops shape as the other tab VMs —
        // structured concurrency keeps them tied to the parent task
        // so tab cancellation / sign-out tears both down at once.
        async let recordsLoop: Void = observeRecords()
        async let drinkTypesLoop: Void = observeCustomDrinkTypes()
        async let drinkSizesLoop: Void = observeCustomDrinkSizes()
        _ = await (recordsLoop, drinkTypesLoop, drinkSizesLoop)
    }

    private func observeRecords() async {
        for await snapshot in recordRepository.observeAll() {
            let now = clock()
            records = snapshot
            // Recompute the four pure-core projections **once per
            // snapshot** and cache them in stored properties. See
            // "Why these are stored" comment above for rationale.
            pins = snapshot.compactMap(GeoMapPin.from)
            rebuildCityIndex(now: now)
            countryAggregates = GeoMapCountryAggregate.compute(records: snapshot, now: now)
            recomputeCities(now: now)
            // Flip `isLoading` only on the first emission. Live
            // refreshes after the initial load aren't "loading" and
            // shouldn't re-show the skeleton.
            if isLoading { isLoading = false }
            // If every record bound to the open records-sheet was
            // deleted under us, dismiss the sheet — otherwise the
            // user sees an empty list with no rows to tap.
            cleanupRecordsSheetIfEmpty()
        }
    }

    /// Merged cities and the projections that count them (C132). Runs per
    /// snapshot and whenever geocoded names arrive.
    private func rebuildCityIndex(now: Date) {
        let index = CityIndex.build(records: records, now: now, localizedNames: cityNames?.names ?? [:])
        cityNames?.localize(index)
        if cityIndex != index { cityIndex = index }
        let newStats = GeoMapStats.compute(records: records, now: now, cityIndex: index)
        if stats != newStats { stats = newStats }
        let newTopLists = GeoMapTopLists.compute(records: records, now: now, cityIndex: index)
        if topLists != newTopLists { topLists = newTopLists }
    }

    public func updateProfileCountryCode(_ code: String) {
        guard code != profileCountryCode else { return }
        profileCountryCode = code
        recomputeCities(now: clock())
    }

    private func recomputeCities(now: Date) {
        let code = HomeCountryResolver.resolve(
            profileCountryCode: profileCountryCode,
            records: records,
            regionCode: regionCode
        )
        if homeCountryCode != code { homeCountryCode = code }
        let summary = code.map {
            GeoMapCityAggregate.compute(records: records, countryCode: $0, now: now)
        } ?? .empty(countryCode: "")
        guard summary != storedCitySummary else { return }
        storedCitySummary = summary
        publishCitySummary()
        localizeMissingCityNames()
    }

    private func publishCitySummary() {
        let renamed = storedCitySummary.renamingCities(localizedCityNames)
        if citySummary != renamed { citySummary = renamed }
    }

    /// One lookup per city the localizer hasn't named yet, newest record's
    /// point (always inside the city, unlike the mean of merged groups).
    /// A fresh snapshot restarts the pass; cached names come back instantly.
    private func localizeMissingCityNames() {
        guard let cityNameLocalizer else { return }
        let pending = storedCitySummary.cities.compactMap { city -> (String, Location.Coordinates)? in
            guard localizedCityNames[city.id] == nil,
                  let newest = city.recordIDs.first.flatMap({ record(byID: $0) }) else { return nil }
            return (city.id, newest.place.coordinates)
        }
        guard !pending.isEmpty else { return }
        cityNameTask?.cancel()
        cityNameTask = Task { [weak self] in
            for (id, coordinates) in pending {
                guard !Task.isCancelled else { return }
                guard let name = await cityNameLocalizer.name(forCityID: id, at: coordinates) else { continue }
                guard let self, !Task.isCancelled else { return }
                self.localizedCityNames[id] = name
                self.publishCitySummary()
            }
        }
    }

    /// Drops `recordsSheetSelection` when none of its member
    /// `recordIDs` survive in the latest snapshot. Called on every
    /// records-stream emit; safe to call when the sheet isn't open
    /// (early-returns).
    private func cleanupRecordsSheetIfEmpty() {
        guard let selection = recordsSheetSelection else { return }
        let anyAlive = selection.recordIDs.contains { record(byID: $0) != nil }
        if !anyAlive {
            recordsSheetSelection = nil
        }
    }

    private func observeCustomDrinkTypes() async {
        for await snapshot in userDrinkTypeRepository.observe(userID: userID) {
            customDrinkTypes = snapshot
        }
    }

    private func observeCustomDrinkSizes() async {
        for await snapshot in userDrinkSizeRepository.observe(userID: userID) {
            customDrinkSizes = snapshot
        }
    }

    public func dismissTopLevelError() {
        topLevelError = nil
    }

    // MARK: - Mode + sheet bindings

    /// Single mutator for the mode pill (D29). Centralising it in a
    /// method (rather than letting the view bind directly) gives us
    /// one place to clear sheet state when the mode changes — a
    /// `selectedCountry` from Countries mode shouldn't survive a
    /// switch to Locations.
    public func setMode(_ mode: GeoMapMode) {
        guard mode != selectedMode else { return }
        selectedMode = mode
        // Drop cross-mode sheet state so the user doesn't open
        // Locations and immediately see a leftover Countries sheet
        // popping up.
        selectedCountry = nil
        recordsSheetSelection = nil
        selectedCity = nil
        isCityListPresented = false
    }

    /// Opens the records sheet with `recordIDs` rendered in
    /// newest-first order. Use the single-id flavour for pin
    /// taps and the multi-id flavour for cluster taps that
    /// fall back to the sheet (GPS-overlap case in
    /// `LocationsMapView`). Pass `nil` to
    /// `recordsSheetSelection` directly via the binding to
    /// dismiss.
    public func presentRecord(byID id: UUID) {
        guard record(byID: id) != nil else {
            recordsSheetSelection = nil
            return
        }
        recordsSheetSelection = GeoMapRecordsSelection(recordIDs: [id])
    }

    public func presentRecords(byIDs ids: [UUID]) {
        let alive = ids.filter { record(byID: $0) != nil }
        guard !alive.isEmpty else {
            recordsSheetSelection = nil
            return
        }
        recordsSheetSelection = GeoMapRecordsSelection(recordIDs: alive)
    }

    /// City-circle tap in "My country" (C118).
    public func presentCity(id: String) {
        guard city(id: id) != nil else { return }
        selectedCity = CitySelection(id: id)
    }

    public func presentCityList() {
        isCityListPresented = true
    }

    /// Merged city of a record (C132).
    public func cityLabel(for record: Record) -> CityLabel? {
        guard let id = cityIndex.cityID(forRecordID: record.id), let city = cityIndex.city(id: id) else { return nil }
        return CityLabel(id: id, name: city.name)
    }

    public func city(id: String) -> GeoMapCity? {
        citySummary.cities.first { $0.id == id }
    }

    /// Newest-first records of a city; empty once the city is gone (its
    /// last cup deleted), which the sheet treats as "dismiss".
    public func recordsForCity(id: String) -> [Record] {
        guard let city = city(id: id) else { return [] }
        return city.recordIDs.compactMap { record(byID: $0) }.sorted { $0.date > $1.date }
    }

    public func dismissRecordsSheet() {
        recordsSheetSelection = nil
    }

    /// Presents the country-tap sheet for `iso`. ISO is uppercased
    /// to mirror the canonical form the polygon renderer keys by;
    /// passing `"fr"` and `"FR"` resolves to the same sheet.
    public func presentCountry(iso: String?) {
        guard let iso = iso?.trimmingCharacters(in: .whitespacesAndNewlines), !iso.isEmpty else {
            selectedCountry = nil
            return
        }
        selectedCountry = CountrySelection(iso: iso.uppercased())
    }

    public func presentStatsSheet() {
        isStatsSheetPresented = true
    }

    public func dismissStatsSheet() {
        isStatsSheetPresented = false
    }

    // MARK: - Country slice

    /// Newest-first list of records belonging to `iso`. Same
    /// defensive future-date filter the pure aggregators apply, so
    /// a dirty repo can't surface impossible rows in the country
    /// sheet. ISO matching is uppercase-canonical to mirror the
    /// `Place.init` write-side normalisation.
    public func recordsForCountry(iso: String) -> [Record] {
        let target = iso
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard !target.isEmpty else { return [] }
        let now = clock()
        return records
            .filter { record in
                guard record.date <= now else { return false }
                guard let code = record.place.countryCode?.uppercased(), !code.isEmpty else {
                    return false
                }
                return code == target
            }
            .sorted { $0.date > $1.date }
    }

    // MARK: - Mutations

    /// Deletes a record by id. Mirrors the pattern in
    /// `CalendarTabViewModel.deleteRecord` and `ChartsViewModel`:
    /// `observeAll()` republishes after the repo confirms, so we do
    /// NOT optimistically pop the row locally.
    ///
    /// Idempotent at the repository level — re-deleting an already-
    /// deleted id is a no-op (the repository contract).
    public func deleteRecord(_ record: Record) async {
        do {
            try await recordRepository.delete(id: record.id)
            // Live stream pushes the new snapshot.
            // C98.1 — fire the global "Removed." toast.
            onRecordDeleted?()
        } catch let error as RecordRepositoryError {
            topLevelError = GeoMapError(repositoryError: error)
        } catch {
            topLevelError = .underlying(String(describing: error))
        }
    }

    // MARK: - View helpers

    /// Read-only `now` access for the UI (e.g. "X days since first
    /// sip" copy in the StatsOverlay). Going through the VM keeps
    /// tests hermetic — `clock()` is the test seam.
    public func now() -> Date { clock() }

    /// O(N) lookup by id — primary call site is the records-sheet
    /// (C60) resolving the `GeoMapPin.id` it was opened with into
    /// the full `Record` row. N is records-count (a few thousand
    /// max for realistic coffee histories), well under one frame;
    /// no need for a sidecar index dictionary.
    public func record(byID id: UUID) -> Record? {
        records.first { $0.id == id }
    }

    /// Live, newest-first slice of records currently bound to the
    /// records sheet. Returns an empty array (which the sheet
    /// treats as "auto-dismiss") when every id was deleted out
    /// from under it.
    public func recordsForCurrentSheet() -> [Record] {
        guard let selection = recordsSheetSelection else { return [] }
        let alive = selection.recordIDs.compactMap { record(byID: $0) }
        return alive.sorted { $0.date > $1.date }
    }
}

// MARK: - GeoMapRecordsSelection

/// Identifiable wrapper around the list of `Record.id`s currently
/// driving the unified records sheet (C60 polish v1).
///
/// Why a wrapper (and a fresh `id` per instance)
/// ---------------------------------------------
///
/// SwiftUI's `.sheet(item:)` re-presents the sheet whenever
/// `item.id` changes. We deliberately mint a fresh `UUID()` per
/// `presentRecord(byID:)` / `presentRecords(byIDs:)` call, so:
///
/// - Two consecutive taps on the *same* pin produce two distinct
///   selection ids — SwiftUI rebuilds the sheet (the delete
///   confirm state resets, `isDeleting` flags clear).
/// - A live-stream re-emit *without* a new tap (e.g. one cluster
///   member was deleted; the records list is now shorter) leaves
///   the wrapper id untouched — the sheet stays mounted, swipe
///   actions don't get cancelled mid-gesture.
public struct GeoMapRecordsSelection: Identifiable, Equatable, Sendable {

    public let id: UUID
    public let recordIDs: [UUID]

    public init(recordIDs: [UUID]) {
        self.id = UUID()
        self.recordIDs = recordIDs
    }
}

// MARK: - CountrySelection

/// Identifiable wrapper around an ISO code so the GeoMap view can
/// drive the country-tap sheet via `.sheet(item:)`. Living next to
/// the VM keeps the binding contract local.
public struct CountrySelection: Identifiable, Equatable, Hashable, Sendable {
    public let iso: String
    public var id: String { iso }

    public init(iso: String) {
        self.iso = iso.uppercased()
    }
}

// MARK: - CitySelection

/// Identifiable wrapper around `GeoMapCity.id` for `.sheet(item:)`.
public struct CitySelection: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
}

// MARK: - GeoMapError

/// User-visible failures the GeoMap screen may render. Lives next to
/// the VM (mirrors `CalendarError` and `ChartsError`) — separate enum
/// from those because the tabs surface different copy / banners.
public enum GeoMapError: Error, Equatable, Sendable {

    /// Repository unreachable on first read with no offline cache.
    case offline

    /// Backend rejected the read or write (security rules
    /// regression). Surfaced as its own case so future regressions
    /// don't silently fall through to `.underlying`.
    case permissionDenied

    /// Anything else.
    case underlying(String)

    init(repositoryError: RecordRepositoryError) {
        switch repositoryError {
        case .notFound:
            // Delete on an already-deleted row — see comment in
            // `deleteRecord(_:)`. We log it as `.underlying` so the
            // banner copy is generic; a happy-path no-op is the
            // correct UX response.
            self = .underlying("notFound on delete")
        case .permissionDenied:
            self = .permissionDenied
        case .offline:
            self = .offline
        case .underlying(let underlying):
            self = .underlying(String(describing: underlying))
        }
    }
}

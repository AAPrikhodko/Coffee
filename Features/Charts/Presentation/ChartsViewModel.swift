import Foundation
import Observation
import SwiftUI
import UIKit

/// Drives the Charts tab.
///
/// Responsibilities
/// ----------------
///
/// 1. Observe `RecordRepository.observeAll()` and the user's custom
///    drink sizes so the chart re-renders the moment a record is
///    added/edited/deleted on this device or another.
/// 2. Pull the latest FX snapshot once and expose it to
///    `ChartsStats.compute(...)`. Failures degrade gracefully —
///    `.spent` totals fall back to same-currency sum + an
///    `unconvertedRecordsCount` counter.
/// 3. Hold the user's chart preferences (period / measure / groupBy
///    / chartType / activeFilters) and persist them via the
///    injected `ChartsPreferences` so the chart looks the same on
///    next launch.
/// 4. On the very first records emit, apply the *smart-default
///    period*: if the user has never picked a period and the
///    current month is empty, switch to `.allTime`. After that
///    point period changes are user-driven and persisted.
/// 5. Recompute `stats` (and `previousStats` for delta-vs-prev
///    subtitle in C45) on every state change.
///
/// Deliberately NOT here
/// ---------------------
///
/// - SwiftUI rendering of donut/bar charts (C45/C46).
/// - CSV/PDF export (C49/C50).
/// - Period sheet UI (C44) — VM exposes `setPeriod` and the sheet
///   is just a presenter.
/// - Drill-down sheets (C46/C47) — VM exposes `applyFilter` and
///   the sheets call it.
@MainActor
@Observable
public final class ChartsViewModel {

    // MARK: - Dependencies

    private let userID: String
    /// User's account-creation timestamp. Floors every period
    /// computed by `ChartsPeriod.interval(...)` and is also passed
    /// straight through to the period-sheet so the start-date picker
    /// can't drift below sign-up.
    public let registeredAt: Date
    private let recordRepository: RecordRepository
    private let userDrinkSizeRepository: UserDrinkSizeRepository
    private let userDrinkTypeRepository: UserDrinkTypeRepository
    private let fxService: FXService
    /// **C49:** exposed (public) so the records sheet can resolve
    /// `record.drinkTypeID` → catalog drink-type for the row's
    /// title text and SF symbol fallback. Stays read-only —
    /// the catalog is loaded once at app start and never mutates.
    public let appCatalogs: AppCatalogs
    private let preferences: ChartsPreferences
    /// ISO 4217 base currency that `.spent` totals (lifetime, period,
    /// records-sheet) report in. Mutable so the view layer can push
    /// profile updates without rebuilding the whole VM (C68 polish v1
    /// — see `HomeViewModel.updateBaseCurrency(_:)` for the full
    /// rationale; same bug, same fix). Always normalized to 3 chars
    /// uppercased; invalid input rejected by `updateBaseCurrency(_:)`.
    public private(set) var baseCurrencyCode: String
    /// C98.1 — see `HomeViewModel.onRecordDeleted` for rationale.
    /// Wired by `RootView` to fire a "Removed." toast on the same
    /// global host that handles save toasts.
    private let onRecordDeleted: (@MainActor () -> Void)?
    /// Device-language city names shared across tabs (C132).
    private let cityNames: CityNameDirectory?
    private let clock: @Sendable () -> Date
    /// Calendar used for all period boundary math. Exposed so the
    /// period-sheet (and any future view that needs to re-derive
    /// week/month boundaries) can stay locale/timezone-consistent
    /// with the VM.
    public let calendar: Calendar

    /// Wall-clock seam read by views that need a "now" value (the
    /// period sheet for picker bounds, etc). Wraps the private
    /// `clock` closure so callers don't see the indirection.
    public func now() -> Date { clock() }

    // MARK: - Public observable state — settings

    /// The active period the chart is reading. Always one of the
    /// presets or a `.custom` range capped to
    /// `registeredAt...clock()`.
    public private(set) var period: ChartsPeriod
    /// Active measure (`.spent` / `.cups` / `.liters`).
    public private(set) var measure: ChartsMeasure
    /// Active group-by dimension. Always inside `availableGroupBys`
    /// after `applyFilter` / `removeFilter` rebalances it.
    public private(set) var groupBy: ChartsGroupBy
    /// Last group-by the **user** explicitly picked via the menu /
    /// `setGroupBy(...)`. Distinct from `groupBy` so that
    /// drill-down cascades (`applyFilter`) don't overwrite the
    /// user's intent. On `removeFilter`, if `preferredGroupBy`
    /// becomes available again we restore it — matching the
    /// "undo my filter, give me back what I had" expectation.
    /// Persisted alongside `groupBy`.
    public private(set) var preferredGroupBy: ChartsGroupBy
    /// Donut vs bar. Persisted; the bar UI lands in C47.
    public private(set) var chartType: ChartsChartType
    /// Filters the user has activated (chip strip + drill-down). The
    /// list is normalised by `ChartsFilterEngine.applyingFilter` —
    /// at most one filter per `Kind`, country values uppercased.
    public private(set) var activeFilters: [ChartsFilter]
    /// Group-by options that are valid given `activeFilters`. Driven
    /// by `ChartsFilterEngine.availableGroupBys` so the segmented
    /// control can hide options that would be redundant (e.g. group
    /// by drink type after filtering on drink type).
    public private(set) var availableGroupBys: [ChartsGroupBy]

    // MARK: - Public observable state — derived

    /// Aggregated stats for the current period/filters/measure. The
    /// view reads it directly to render the donut, list, and total.
    public private(set) var stats: ChartsStats
    /// Same `compute` against `period.previous(...)`. `nil` when the
    /// previous period is undefined (`.allTime` and floored
    /// `.custom`/preset ranges that bottom out at registration).
    public private(set) var previousStats: ChartsStats?

    /// Most recent records emission. Exposed primarily so the
    /// drill-down list (C46) can show row-level detail without
    /// re-fetching.
    public private(set) var records: [Record] = []
    /// Merged cities of `records` (C132): city grouping and the city
    /// filter key on its ids.
    public private(set) var cityIndex: CityIndex = .empty
    /// Custom drink sizes refreshed live. Drives volume resolution
    /// for the `.liters` measure.
    public private(set) var customDrinkSizes: [UserDrinkSize] = []
    /// Custom drink types refreshed live. Drives display resolution
    /// of `.drinkType` filter chips (custom records are stored as
    /// the user's UUID — without this the chip would render the
    /// raw UUID).
    public private(set) var customDrinkTypes: [UserDrinkType] = []
    /// FX snapshot used by the current `stats`. Exposed for the
    /// "rates as of …" disclosure.
    public private(set) var fxSnapshot: FXSnapshot?

    /// `true` until the first records emit arrives. The view shows
    /// a skeleton until then, then commits to either the empty or
    /// populated state — it never blinks between them.
    public private(set) var isLoading: Bool = true
    /// Top-level error banner state.
    public private(set) var topLevelError: ChartsError?

    // MARK: - Init

    /// - Parameters:
    ///   - userID: Authenticated user. Used to scope the custom
    ///     drink sizes observer.
    ///   - registeredAt: User's account creation date — the floor
    ///     for every `period.interval(...)` call. Comes from
    ///     `UserProfile.createdAt`.
    ///   - recordRepository: Source of truth for records.
    ///   - userDrinkSizeRepository: Live custom sizes for the
    ///     volume resolver.
    ///   - fxService: One-shot FX snapshot lookup.
    ///   - appCatalogs: System catalog. Used for system-size
    ///     volumes and for resolving filters (drink type names,
    ///     etc.) in the UI; the VM only needs `drinkSizes`.
    ///   - preferences: Persistence for the user's chart settings.
    ///   - baseCurrencyCode: ISO 4217 code that `.spent` totals are
    ///     reported in.
    ///   - clock: Test seam.
    ///   - calendar: Test seam.
    public init(
        userID: String,
        registeredAt: Date,
        recordRepository: RecordRepository,
        userDrinkSizeRepository: UserDrinkSizeRepository,
        userDrinkTypeRepository: UserDrinkTypeRepository = InMemoryUserDrinkTypeRepository(),
        fxService: FXService,
        appCatalogs: AppCatalogs,
        preferences: ChartsPreferences,
        baseCurrencyCode: String,
        cityNames: CityNameDirectory? = nil,
        clock: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current,
        onRecordDeleted: (@MainActor () -> Void)? = nil
    ) {
        self.userID = userID
        self.cityNames = cityNames
        // Day-level floor, like AddRecord validation and the Calendar:
        // a record logged earlier on the sign-up day (a guest's first
        // cup, a Calendar entry) is legal there, so it must count here.
        self.registeredAt = calendar.startOfDay(for: registeredAt)
        self.recordRepository = recordRepository
        self.userDrinkSizeRepository = userDrinkSizeRepository
        self.userDrinkTypeRepository = userDrinkTypeRepository
        self.fxService = fxService
        self.appCatalogs = appCatalogs
        self.preferences = preferences
        let uppercased = baseCurrencyCode.uppercased()
        let normalised = uppercased.count == 3 ? uppercased : "USD"
        self.baseCurrencyCode = normalised
        self.clock = clock
        self.calendar = calendar
        self.onRecordDeleted = onRecordDeleted

        self.period = .thisMonth
        self.measure = .spent
        self.groupBy = .drinkType
        self.preferredGroupBy = .drinkType
        self.chartType = .donut
        self.activeFilters = []
        self.availableGroupBys = ChartsFilterEngine.availableGroupBys(activeFilters: [])
        self.stats = .empty(
            baseCurrencyCode: normalised,
            measure: .spent,
            groupBy: .drinkType
        )
        self.previousStats = nil
        cityNames?.onChange { [weak self] in
            guard let self, self.rebuildCityIndex() else { return }
            self.recompute()
        }
    }

    // MARK: - Lifecycle

    /// Latches `true` after the first `start()` cycle has hydrated
    /// preferences and loaded the initial FX snapshot. C90.b split:
    /// observation streams must restart on every `.task` cycle (tab
    /// switches cancel the host's task), but the bootstrap shouldn't
    /// re-load preferences on every re-entry.
    private var hasBootstrapped = false
    private var hasAppliedSmartDefault = false

    /// Entry point invoked from `ChartsView.task`. Re-runs each time
    /// SwiftUI re-spawns the host's task (typically every Charts tab
    /// re-selection). Bootstrap (preferences hydration + initial FX
    /// load) is gated; observation streams always restart so the
    /// Firestore listener stays bound for the lifetime of each
    /// `.task` cycle. See `HomeViewModel.start()` doc-comment for
    /// the full C90.b root-cause analysis.
    public func start() async {
        if !hasBootstrapped {
            hasBootstrapped = true
            // Hydrate from persistence first so the very first stats
            // computation already reflects the user's last session.
            let saved = preferences.loadAll()
            if let savedPeriod = saved.period {
                period = savedPeriod
                // User picked a period before — never auto-switch.
                hasAppliedSmartDefault = true
            }
            if let savedMeasure = saved.measure { measure = savedMeasure }
            if let savedChartType = saved.chartType { chartType = savedChartType }
            activeFilters = ChartsFilterEngine.normaliseFilters(saved.activeFilters)
            availableGroupBys = ChartsFilterEngine.availableGroupBys(activeFilters: activeFilters)
            // Hydrate user-preferred groupBy first (it persists across
            // cascades), then resolve the *active* groupBy against the
            // current filters — falling back to the preferred when the
            // saved active value isn't available right now.
            preferredGroupBy = saved.preferredGroupBy ?? saved.groupBy ?? .drinkType
            let savedActive = saved.groupBy ?? preferredGroupBy
            groupBy = ChartsFilterEngine.resolvedGroupBy(
                preferring: savedActive,
                activeFilters: activeFilters
            ) ?? preferredGroupBy

            // FX snapshot first so initial recompute uses cached rates.
            await loadFXSnapshot(isInitial: true)

            recompute()
        }

        async let recordsLoop: Void = observeRecords()
        async let drinkSizesLoop: Void = observeCustomDrinkSizes()
        async let drinkTypesLoop: Void = observeCustomDrinkTypes()
        _ = await (recordsLoop, drinkSizesLoop, drinkTypesLoop)
    }

    private func observeRecords() async {
        for await snapshot in recordRepository.observeAll() {
            records = snapshot
            rebuildCityIndex()
            if !hasAppliedSmartDefault {
                applySmartDefaultPeriod(records: snapshot)
                hasAppliedSmartDefault = true
            }
            isLoading = false
            recompute()
        }
    }

    private func observeCustomDrinkTypes() async {
        for await types in userDrinkTypeRepository.observe(userID: userID) {
            customDrinkTypes = types
        }
    }

    private func observeCustomDrinkSizes() async {
        for await sizes in userDrinkSizeRepository.observe(userID: userID) {
            customDrinkSizes = sizes
            // `liters` resolution depends on the size catalog —
            // unconverted counts and volume totals can shift when
            // a custom size is renamed/removed/added.
            if measure == .liters {
                recompute()
            }
        }
    }

    /// Re-fetches the latest FX snapshot. Wired to the user-facing
    /// "retry" action on the FX banner (and to the pull-to-refresh
    /// gesture in C48).
    public func refreshFXSnapshot() async {
        await loadFXSnapshot(isInitial: false)
        recompute()
    }

    /// Adopts a new base currency from the user's profile and
    /// recomputes period stats against the cached `fxSnapshot`
    /// (no FX re-fetch — `FXSnapshot.convert` is currency-agnostic).
    /// Mirrors `HomeViewModel.updateBaseCurrency(_:)` — same C68
    /// polish v1 bug, same shape of fix. Wired via
    /// `.onChange(of: baseCurrencyCode)` in `ChartsView`. Idempotent
    /// on equal codes; rejects non-ISO-shaped input.
    public func updateBaseCurrency(_ code: String) {
        let normalised = code.uppercased()
        guard normalised.count == 3,
              normalised != baseCurrencyCode else { return }
        baseCurrencyCode = normalised
        recompute()
    }

    public func dismissTopLevelError() {
        topLevelError = nil
    }

    // MARK: - View helpers

    /// Whether `goToPreviousPeriod()` would do anything. Used by the
    /// period-nav header to disable the chevron when shifting back
    /// would land entirely before `registeredAt`.
    public var canGoToPreviousPeriod: Bool {
        period.previous(now: clock(), registeredAt: registeredAt, calendar: calendar) != nil
    }

    /// Whether `goToNextPeriod()` would do anything. The chevron is
    /// disabled at "now" — shifting forward into the future is
    /// suppressed at the domain layer (`ChartsPeriod.next` returns
    /// `nil`).
    public var canGoToNextPeriod: Bool {
        period.next(now: clock(), registeredAt: registeredAt, calendar: calendar) != nil
    }

    /// Pre-computed chip presentation for the current period — the
    /// view picks between localised key (preset) and pre-formatted
    /// literal (custom range) without re-deriving the rule itself.
    public var periodChipPresentation: ChartsPeriod.ChipPresentation {
        period.chipPresentation(
            now: clock(),
            registeredAt: registeredAt,
            calendar: calendar
        )
    }

    /// Chip presentation for the period that immediately precedes
    /// the current one. Used by the hero card to render the
    /// "vs Apr" / "vs 1-7 May" delta context line. Returns `nil`
    /// when no predecessor exists (e.g. `.allTime`, or the
    /// previous slot would fall entirely before `registeredAt`).
    public var previousPeriodChipPresentation: ChartsPeriod.ChipPresentation? {
        period.previous(
            now: clock(),
            registeredAt: registeredAt,
            calendar: calendar
        )?.chipPresentation(
            now: clock(),
            registeredAt: registeredAt,
            calendar: calendar
        )
    }

    /// Resolver the filter chip strip uses to render emojis / flags /
    /// names from a `ChartsFilter`. Built fresh from the current
    /// `customDrinkTypes` snapshot — cheap (a few dictionary
    /// inserts) and decouples the strip from `AppCatalogs` /
    /// repository internals.
    public var filterDisplayResolver: ChartsFilterDisplayResolver {
        var cityNamesByID: [String: String] = [:]
        for city in cityIndex.cities { cityNamesByID[city.id] = city.name }
        return ChartsFilterDisplayResolver.live(
            appCatalogs: appCatalogs,
            customDrinkTypes: customDrinkTypes,
            cityNames: cityNamesByID
        )
    }

    // MARK: - Records sheet (C49)

    /// Records the C49 records sheet should display for the current
    /// `period × activeFilters × selectedItemID` slice.
    ///
    /// The count of returned records must match the hero card's
    /// `topRightBadge` exactly (the badge reads
    /// `selectedItem?.recordCount ?? stats.recordsInPeriod`),
    /// otherwise the user sees "6 записей" on the badge and a
    /// different count when the sheet opens. The `ChartsRecordsQuery`
    /// helper replays the same filter pipeline `ChartsStats.compute`
    /// uses, plus an extra "selected sector" filter when
    /// `selectedItemID` is set.
    ///
    /// Sort: newest first by `record.date`, ties broken by id.
    /// Apple Health Steps + Wallet Transactions both surface
    /// records this way without sub-sectioning by date.
    ///
    /// **Cost:** O(N) over `records` plus an O(N log N) sort. N is
    /// small (≤ ~2000 in any realistic user account today),
    /// recomputed only when the sheet is on screen and the body
    /// re-renders — cheap.
    public func recordsForSheet(selectedItemID: String?) -> [Record] {
        let selection: ChartsRecordsQuery.Selection?
        if let selectedItemID,
           let item = stats.items.first(where: { $0.id == selectedItemID }) {
            selection = ChartsRecordsQuery.Selection(
                groupBy: stats.groupBy,
                filterValue: item.filterValue
            )
        } else {
            selection = nil
        }
        return ChartsRecordsQuery.recordsForSheet(
            all: records,
            period: period,
            registeredAt: registeredAt,
            now: clock(),
            calendar: calendar,
            activeFilters: activeFilters,
            selection: selection,
            cityIndex: cityIndex
        )
    }

    // MARK: - PDF report (C51d)

    /// Builds a render-ready `ChartsPDFReport` for the **same slice**
    /// the records sheet is showing — same `period × activeFilters
    /// × selectedItemID` as `recordsForSheet(...)`. Threading the
    /// data through the pure-core `ChartsPDFReport.build(...)` keeps
    /// the renderer (`ChartsPDFRenderer`) decoupled from the live
    /// view-model graph.
    ///
    /// `documentTitle` and `locale` are caller-supplied so the call
    /// site (a SwiftUI view) can pin them to `String(localized:)` /
    /// `Locale.current` at the point of the share tap, rather than
    /// us reading process-wide state from inside the VM.
    ///
    /// `groupItemDisplayName` is wired from `filterDisplayResolver`
    /// — the same closure the recap header uses, so the breakdown
    /// table in the PDF reads identically to the on-screen filter
    /// chips and donut tooltips.
    public func pdfReport(
        selectedItemID: String?,
        locale: Locale,
        documentTitle: String
    ) -> ChartsPDFReport {
        let resolver = filterDisplayResolver
        let activeFilterTexts: [String] = activeFilters.map { filter in
            let display = resolver.display(filter)
            if let leading = display.leading, !leading.isEmpty {
                return "\(leading) \(display.title)"
            }
            return display.title
        }
        let displayNameForGroupItem: (ChartsGroupItem) -> String = { item in
            // Mirror the recap-header resolution path: nil
            // `filterValue` → "Other" bucket; otherwise hand off
            // to the display resolver under the right `Kind`.
            guard let filterValue = item.filterValue else {
                return String(localized: "charts.donut.selected.unknown", locale: locale)
            }
            let kind: ChartsFilter.Kind
            switch self.stats.groupBy {
            case .drinkType: kind = .drinkType
            case .country:   kind = .country
            case .city:      kind = .city
            }
            let display = resolver.display(ChartsFilter(kind: kind, value: filterValue))
            if let leading = display.leading, !leading.isEmpty {
                return "\(leading) \(display.title)"
            }
            return display.title
        }
        return ChartsPDFReport.build(
            records: recordsForSheet(selectedItemID: selectedItemID),
            stats: stats,
            previousStats: previousStats,
            activeFilterTexts: activeFilterTexts,
            period: period,
            registeredAt: registeredAt,
            now: clock(),
            catalogs: appCatalogs,
            customDrinkTypes: customDrinkTypes,
            customDrinkSizes: customDrinkSizes,
            calendar: calendar,
            locale: locale,
            documentTitle: documentTitle,
            groupItemDisplayName: displayNameForGroupItem
        )
    }

    /// Snapshot of the current donut chart for embedding into the
    /// PDF cover page. Pure-presentation: builds the same SwiftUI
    /// view the hero card renders, hands it to `ImageRenderer`, and
    /// returns a 3×-scale `UIImage` (so the 240pt PDF cell stays
    /// crisp on Retina print previews).
    ///
    /// Returns `nil` when there's nothing to draw — an empty slice,
    /// or `ImageRenderer` fails to materialise (rare; usually a
    /// missing window scene). The renderer treats that the same as
    /// "skip the donut section", so a nil here just compresses the
    /// cover page; it never blocks the export.
    @MainActor
    public func donutSnapshotForPDF() -> UIImage? {
        guard !stats.items.isEmpty else { return nil }
        let donut = ChartsDonutChart(
            items: stats.items,
            selectedItemID: nil,
            onSelectionChange: { _ in },
            centerIconName: nil
        )
        .frame(width: 360, height: 360)
        let renderer = ImageRenderer(content: donut)
        renderer.scale = 3
        renderer.proposedSize = .init(width: 360, height: 360)
        return renderer.uiImage
    }

    /// Deletes a record. Idempotent — `RecordRepository.delete(id:)`
    /// is a no-op for ids that have already been removed (e.g.
    /// after another device's deletion has just propagated).
    ///
    /// The `observeAll()` stream pushes a fresh snapshot once the
    /// repo confirms, which fires `recompute()` and re-renders both
    /// the chart and the open sheet. We deliberately don't
    /// optimistically pop the row from a local copy: the live stream
    /// is the source of truth, and a brief 1-frame "still there"
    /// state is preferable to an inconsistent UI if the delete fails.
    ///
    /// On failure we surface a transient error via `topLevelError`
    /// so the alert path that already exists for FX errors picks it
    /// up. The user sees "Could not delete the record" and can
    /// retry; the row stays in place.
    public func deleteRecord(_ record: Record) async {
        do {
            try await recordRepository.delete(id: record.id)
            // observeAll() pushes the new snapshot → recompute()
            // fires automatically. Nothing else to do here.
            // C98.1 — fire the global "Removed." toast.
            onRecordDeleted?()
        } catch let error as RecordRepositoryError {
            topLevelError = ChartsError(repositoryError: error)
        } catch {
            topLevelError = .underlying(String(describing: error))
        }
    }

    // MARK: - Settings — period

    /// Sets the active period to `period` (capped against
    /// `registeredAt`/`now` by `ChartsPeriod.interval`).
    public func setPeriod(_ period: ChartsPeriod) {
        self.period = period
        // User picked something explicitly — stop offering the smart
        // fallback even if the new period is empty.
        hasAppliedSmartDefault = true
        persistPreferences()
        recompute()
    }

    /// Shifts the period one step into the past (e.g. this-month →
    /// last-month). No-op when `period.previous(...)` returns `nil`
    /// (e.g. `.allTime`, or when shifting would land before the
    /// registration floor).
    public func goToPreviousPeriod() {
        guard let prev = period.previous(now: clock(), registeredAt: registeredAt, calendar: calendar) else { return }
        setPeriod(prev)
    }

    /// Shifts the period one step into the future. Capped at "now"
    /// — `period.next(...)` returns `nil` when there's no later
    /// period to display.
    public func goToNextPeriod() {
        guard let next = period.next(now: clock(), registeredAt: registeredAt, calendar: calendar) else { return }
        setPeriod(next)
    }

    /// Re-applies the smart default. Useful for the "no records in
    /// this period — show me everything" empty-state action.
    public func resetPeriodToDefault() {
        applySmartDefaultPeriod(records: records, force: true)
        persistPreferences()
        recompute()
    }

    // MARK: - Settings — measure / groupBy / chartType

    public func setMeasure(_ measure: ChartsMeasure) {
        self.measure = measure
        persistPreferences()
        recompute()
    }

    /// Sets the group-by dimension if it's currently available.
    /// Otherwise falls back to the closest available option via
    /// `resolvedGroupBy(...)`. Returns the value actually applied
    /// so callers (e.g. the segmented control) can sync their
    /// selection state.
    ///
    /// **Side-effect:** also stamps `preferredGroupBy` with the
    /// argument the caller passed (not the resolved value) — this
    /// is the source of truth for "what the user wanted", and
    /// `removeFilter` later restores from it.
    @discardableResult
    public func setGroupBy(_ groupBy: ChartsGroupBy) -> ChartsGroupBy {
        let resolved = ChartsFilterEngine.resolvedGroupBy(
            preferring: groupBy,
            activeFilters: activeFilters
        ) ?? groupBy
        self.groupBy = resolved
        // Stamp the **requested** value, not the resolved one. If
        // the user picks `.city` while it's temporarily hidden, we
        // still record that intent — once the filter mix re-enables
        // city, the next `removeFilter` will restore back to it.
        self.preferredGroupBy = groupBy
        persistPreferences()
        recompute()
        return resolved
    }

    public func setChartType(_ type: ChartsChartType) {
        self.chartType = type
        persistPreferences()
        // Chart type is purely presentational — `stats` doesn't
        // depend on it. We still persist immediately so the choice
        // survives the next launch.
    }

    // MARK: - Settings — filters

    /// Adds (or replaces, per `Kind`) a filter and advances the
    /// active `groupBy` along the drill-chain so the user sees a
    /// useful breakdown next.
    ///
    /// We always call `nextGroupBy(...)` first — it walks the
    /// chain `[drinkType, country, city]` past the current axis
    /// regardless of whether the current axis is still available.
    /// When the chain is exhausted (terminal "all filters
    /// applied" state, or `current` is at chain end with no later
    /// option available) we fall back to `resolvedGroupBy(...)`,
    /// which tolerates the current axis if it's still present.
    ///
    /// **`preferredGroupBy` is intentionally not touched.** That
    /// field records *what the user wanted*, not the cascade
    /// state. A subsequent `removeFilter` consults it to undo
    /// the cascade.
    public func applyFilter(_ filter: ChartsFilter) {
        activeFilters = ChartsFilterEngine.applyingFilter(filter, to: activeFilters)
        availableGroupBys = ChartsFilterEngine.availableGroupBys(activeFilters: activeFilters)

        if let next = ChartsFilterEngine.nextGroupBy(after: groupBy, activeFilters: activeFilters) {
            groupBy = next
        } else if let resolved = ChartsFilterEngine.resolvedGroupBy(
            preferring: groupBy,
            activeFilters: activeFilters
        ) {
            groupBy = resolved
        }

        persistPreferences()
        recompute()
    }

    /// Removes a filter. Cascades country→city per
    /// `ChartsFilterEngine.removingFilter` so dropping a country
    /// also drops a redundant city pin.
    ///
    /// **GroupBy restoration:** when the removed filter widens the
    /// available group-by set, we prefer to restore the user's
    /// last manually-picked axis (`preferredGroupBy`). This is
    /// the inverse of an `applyFilter` cascade: undo the filter,
    /// undo the cascade. If `preferredGroupBy` is still
    /// unavailable (e.g. user removed *one* of two filters and
    /// preferred axis still needs the others gone), we fall back
    /// to resolving against the current `groupBy`.
    public func removeFilter(_ filter: ChartsFilter) {
        activeFilters = ChartsFilterEngine.removingFilter(filter, from: activeFilters)
        availableGroupBys = ChartsFilterEngine.availableGroupBys(activeFilters: activeFilters)

        if availableGroupBys.contains(preferredGroupBy) {
            groupBy = preferredGroupBy
        } else if let resolved = ChartsFilterEngine.resolvedGroupBy(
            preferring: groupBy,
            activeFilters: activeFilters
        ) {
            groupBy = resolved
        }

        persistPreferences()
        recompute()
    }

    /// Drops every active filter in one go. Used by the "Clear all"
    /// action in the filter chip strip. Same restoration rule as
    /// `removeFilter`: prefer the user-stamped `preferredGroupBy`
    /// over the cascaded `groupBy` when both are available.
    public func clearFilters() {
        guard !activeFilters.isEmpty else { return }
        activeFilters = []
        availableGroupBys = ChartsFilterEngine.availableGroupBys(activeFilters: [])
        if availableGroupBys.contains(preferredGroupBy) {
            groupBy = preferredGroupBy
        } else if !availableGroupBys.contains(groupBy),
                  let resolved = ChartsFilterEngine.resolvedGroupBy(
                      preferring: groupBy,
                      activeFilters: []
                  ) {
            groupBy = resolved
        }
        persistPreferences()
        recompute()
    }

    // MARK: - Private

    private func loadFXSnapshot(isInitial: Bool) async {
        do {
            let snapshot = try await fxService.latestSnapshot()
            fxSnapshot = snapshot
        } catch let error as FXServiceError {
            // Silent on cold launch — record-level totals still
            // render via same-currency sum. Surface an error only on
            // an explicit retry, matching Home behaviour.
            if !isInitial, case .offline = error {
                topLevelError = .fxOffline
            } else {
                fxSnapshot = nil
            }
        } catch {
            fxSnapshot = nil
        }
    }

    private func applySmartDefaultPeriod(records snapshot: [Record], force: Bool = false) {
        // Smart default fires only once per session unless `force`
        // is set (the `resetPeriodToDefault()` path). The rule is
        // simple: if the user has never picked a period AND
        // `.thisMonth` has zero records, fall back to `.allTime`
        // so the first paint isn't an empty donut.
        guard force || !hasAppliedSmartDefault else { return }
        let monthInterval = ChartsPeriod.thisMonth.interval(
            now: clock(),
            registeredAt: registeredAt,
            calendar: calendar
        )
        let hasRecordsInMonth = snapshot.contains { monthInterval.contains($0.date) }
        if hasRecordsInMonth || snapshot.isEmpty {
            // Either there's data this month, or the user is brand
            // new — `.thisMonth` is fine as a starting point in both
            // cases.
            period = .thisMonth
        } else {
            period = .allTime
        }
    }

    private func recompute() {
        let resolver = makeResolver()
        let now = clock()
        stats = computeStats(for: period, now: now, resolver: resolver)
        if let prevPeriod = period.previous(now: now, registeredAt: registeredAt, calendar: calendar) {
            previousStats = computeStats(for: prevPeriod, now: now, resolver: resolver)
        } else {
            previousStats = nil
        }
    }

    /// **C48 helper** — pure `ChartsStats.compute(...)` against an
    /// arbitrary `period`, threading the VM's current `records`,
    /// `activeFilters`, `measure`, `groupBy`, FX snapshot, and
    /// resolver. Exposed so the carousel can ask for stats of
    /// *any* page (prev-of-prev, next-of-next, or custom hops) on
    /// demand without forcing the VM to maintain extra observable
    /// state.
    ///
    /// Cheap by design — `compute(...)` is one O(N) pass over
    /// records, and N is small (≤ ~2000 in any realistic user
    /// account today). Memoising on `period` would save a couple
    /// of microseconds at the cost of cache-invalidation
    /// complexity; deferred to a known debt entry.
    public func computeStats(for period: ChartsPeriod) -> ChartsStats {
        computeStats(for: period, now: clock(), resolver: makeResolver())
    }

    /// **C48 helper** — `(stats, previousStats)` pair for a single
    /// carousel page. The carousel renders three of these (or fewer
    /// at edges) so each `ChartsHeroCard` peek shows real delta
    /// chrome, not just a hero number. For the centre page the
    /// caller can short-circuit to the VM's already-computed
    /// `(stats, previousStats)` — this helper covers the
    /// neighbouring pages where there's no observable cache.
    ///
    /// Cost: at most **two** `compute(...)` calls per neighbour
    /// page; the carousel ends up doing 4 extra calls (prev's
    /// prev, prev, next, next's next) around the centre. Same
    /// O(N) reasoning as `computeStats(for:)` — fine at present
    /// scale.
    public func pageStats(
        for period: ChartsPeriod
    ) -> (stats: ChartsStats, previousStats: ChartsStats?) {
        let now = clock()
        let resolver = makeResolver()
        let stats = computeStats(for: period, now: now, resolver: resolver)
        let prevPeriod = period.previous(
            now: now,
            registeredAt: registeredAt,
            calendar: calendar
        )
        let prevStats = prevPeriod.map {
            computeStats(for: $0, now: now, resolver: resolver)
        }
        return (stats, prevStats)
    }

    /// Internal variant that lets `recompute()` reuse a single
    /// `now` + `resolver` across the three calls (current,
    /// previous, next). Called by the public one with a freshly
    /// fetched `now` / resolver — production callers don't see
    /// the indirection.
    private func computeStats(
        for period: ChartsPeriod,
        now: Date,
        resolver: ChartsResolver
    ) -> ChartsStats {
        ChartsStats.compute(
            records: records,
            period: period,
            registeredAt: registeredAt,
            now: now,
            calendar: calendar,
            activeFilters: activeFilters,
            measure: measure,
            groupBy: groupBy,
            baseCurrencyCode: baseCurrencyCode,
            fxSnapshot: fxSnapshot,
            resolver: resolver,
            cityIndex: cityIndex
        )
    }

    /// Merged cities of `records` with the geocoded names known so far.
    /// Returns whether the index changed.
    @discardableResult
    private func rebuildCityIndex() -> Bool {
        let index = CityIndex.build(records: records, now: clock(), localizedNames: cityNames?.names ?? [:])
        cityNames?.localize(index)
        reresolveCityFilter(in: index)
        guard cityIndex != index else { return false }
        cityIndex = index
        return true
    }

    /// A city filter holds a `CityIndex` id, and ids change when groups
    /// merge; filters saved before C132 hold the raw name. Re-pins the
    /// filter to the current id so it keeps matching.
    /// Unresolvable values stay: they match nothing until the city
    /// comes back, and the chip still lets the user remove them.
    private func reresolveCityFilter(in index: CityIndex) {
        var changed = false
        let resolved = activeFilters.map { filter -> ChartsFilter in
            guard filter.kind == .city,
                  let id = index.resolveCityFilterValue(filter.value),
                  id != filter.value else { return filter }
            changed = true
            return ChartsFilter(kind: .city, value: id)
        }
        guard changed else { return }
        activeFilters = resolved
        persistPreferences()
    }

    private func makeResolver() -> ChartsResolver {
        // Build a single dictionary keyed on the same id format the
        // Record holds (system catalog uses string ids, custom
        // sizes use UUID strings), then freeze it as `let` so the
        // @Sendable closure captures an immutable snapshot —
        // subsequent `customDrinkSizes` emissions don't mutate
        // stats from under us.
        var building: [String: Int] = [:]
        for size in appCatalogs.drinkSizes { building[size.id] = size.volumeML }
        for size in customDrinkSizes { building[size.id.uuidString] = size.volumeML }
        let map = building
        return ChartsResolver { id in map[id] }
    }

    private func persistPreferences() {
        preferences.save(
            ChartsPreferenceState(
                period: period,
                measure: measure,
                groupBy: groupBy,
                preferredGroupBy: preferredGroupBy,
                chartType: chartType,
                activeFilters: activeFilters
            )
        )
    }
}

// MARK: - ChartsError

/// User-visible failures the Charts screen may render.
public enum ChartsError: Error, Equatable, Sendable {
    /// Repository unreachable on first read with no offline cache.
    case offline
    /// Backend rejected the read (security rules regression). Mapped
    /// explicitly so future regressions don't fall through to
    /// `.underlying`.
    case permissionDenied
    /// FX refresh failed on a manual retry. Stats keep rendering
    /// with cached rates or same-currency sum.
    case fxOffline
    /// Anything else.
    case underlying(String)

    init(repositoryError: RecordRepositoryError) {
        switch repositoryError {
        case .notFound:
            self = .underlying("notFound on observe")
        case .permissionDenied:
            self = .permissionDenied
        case .offline:
            self = .offline
        case .underlying(let underlying):
            self = .underlying(String(describing: underlying))
        }
    }
}

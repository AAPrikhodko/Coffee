import SwiftUI
import TipKit

/// Top-level Charts tab.
///
/// **C43** built the structural skeleton; **C44** added the period
/// sheet; **C45 + v5 polish** introduced the donut and the new
/// hero-card layout (top-left value+delta, top-right records badge,
/// centred donut). **C46** folded the period nav into the filter
/// chip strip (period is now the first, non-removable chip), added
/// the GroupBy pill+menu under the measure switcher, and the
/// drill-down list under that.
///
/// Lifecycle ownership
/// -------------------
///
/// The view-model is owned by `RootView` (kept alive across tab
/// switches) and handed in here as a `@Bindable`. We call
/// `vm.start()` from `.task` — `start()` is idempotent so re-entries
/// when the user toggles tabs are no-ops.
struct ChartsView: View {

    @Bindable var viewModel: ChartsViewModel

    /// Entitlements gate (C51d). Threaded through to `RecordsSheet`
    /// so the export menu can lock the PDF row for Free users.
    let entitlementsService: any EntitlementsService

    /// User's profile base currency (C68 polish v1). Drives the
    /// `.onChange` push into `viewModel.updateBaseCurrency(_:)` so
    /// `EditProfileSheet`-initiated currency changes flow into
    /// Charts totals without rebuilding the view-model. Kept as a
    /// plain `String` (not the full `UserProfile`) — Charts has no
    /// other dependency on profile fields, threading the whole
    /// struct would widen the surface for zero gain.
    let baseCurrencyCode: String

    /// C101b: opens the AddRecord form in edit mode for a record the
    /// user is looking at. Optional so previews can render without an
    /// AddRecord dependency graph.
    let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?

    /// Period sheet (C44) presentation flag. Lives on the view because
    /// it's a pure UI affordance — the view-model has no business
    /// knowing whether a modal is on screen, only what `period` value
    /// the user committed to. Tapping the period chip in the filter
    /// strip sets this `true`; sheet's `onApply` calls
    /// `viewModel.setPeriod(...)`.
    @State private var isPeriodSheetPresented: Bool = false

    /// **D11 (polish v2.2):** donut sector / list-row selection
    /// hoisted from `ChartsHeroCard`'s private `@State` to the
    /// view, so both the chart and the drill-down list can react
    /// to the same id. `nil` = nothing selected.
    @State private var selectedItemID: String?

    /// **D12-2 (polish v2.4):** cross-fade alpha for the chart +
    /// list block when the period changes. Animated `0.45` →
    /// `1.0` over ~250 ms so the user sees a clear "data
    /// refreshed" beat instead of an in-place number swap.
    /// Sticky-header chips stay opaque — the fade is for the
    /// scrolling content below.
    @State private var contentCrossfade: Double = 1.0

    /// **C48 — Fork 3 (b):** records what triggered the most
    /// recent period change so `runPeriodCrossfade()` can
    /// suppress itself on swipe-driven commits (the swipe is
    /// already the motion cue; double-animation reads as
    /// smudged). External commits — period sheet apply, the
    /// future "tap chevron in empty state" — keep the
    /// cross-fade. The carousel sets this to `.swipe` right
    /// before calling `viewModel.setPeriod`; we reset it to
    /// `.external` after consuming so the next external commit
    /// behaves correctly.
    @State private var lastPeriodChangeSource: ChartsPeriodChangeSource = .external

    /// **C49:** records sheet presentation flag. Tapping the
    /// `topRightBadge` ("N записей") in `ChartsHeroCard` flips this
    /// `true`; the sheet captures the current `selectedItemID` at
    /// presentation time and re-derives the row list from
    /// `viewModel.recordsForSheet(...)` on every observation tick.
    /// We deliberately don't pass `selectedItemID` as a `@Binding`
    /// to the sheet — selection is a chart-side concept and
    /// changing it from inside the sheet would be confusing.
    @State private var isRecordsSheetPresented: Bool = false

    /// C114: period → switchers → group-by, one popover at a time.
    @State private var tipGroup = TipGroup.charts(generation: TipsCenter.shared.generation)

    var body: some View {
        NavigationStack {
            // Charts polish v2: scroll-lock pattern matching the
            // Calendar tab.
            //
            // Previously `ChartsView` was one big ScrollView with a
            // pinned section header (filter chips only). That left
            // the hero card scrolling away under the user's thumb
            // mid-analysis, and there was no anchor for "what am I
            // looking at right now". Calendar already established
            // the inverse pattern (fixed grid + scrolling list +
            // sticky CTA); this aligns Charts to the same shape:
            //
            //   - inline nav title (`.inline`, no large→small
            //     animation)
            //   - sticky top section: chips → switchers → hero
            //     card → groupBy
            //   - scroll-lock divider (`AppDivider`) marks where
            //     the static chrome ends
            //   - scrollable body: only the items list
            //   - no bottom CTA — Charts is read-only, the user
            //     adds records from Home / Calendar
            //
            // The cross-fade and pull-to-refresh both move down
            // onto the items scroll area, so visual feedback fires
            // exactly where the data refresh happens.
            VStack(spacing: 0) {
                stickyChrome
                AppDivider()
                ScrollView {
                    ChartsItemListSection(
                        items: viewModel.stats.items,
                        measure: viewModel.stats.measure,
                        baseCurrencyCode: viewModel.stats.baseCurrencyCode,
                        groupBy: viewModel.stats.groupBy,
                        activeFilters: viewModel.activeFilters,
                        isChainExhausted: viewModel.availableGroupBys.isEmpty,
                        resolver: viewModel.filterDisplayResolver,
                        selectedItemID: selectedItemID,
                        onApplyFilter: viewModel.applyFilter,
                        onClearFilters: viewModel.clearFilters
                    )
                    .padding(.top, AppSpacing.md)
                    .padding(.bottom, AppSpacing.xxl)
                    .opacity(contentCrossfade)
                    .onChange(of: viewModel.period) { _, _ in
                        runPeriodCrossfade()
                    }
                }
                .scrollDismissesKeyboard(.immediately)
                .refreshable {
                    await viewModel.refreshFXSnapshot()
                }
            }
            .background(Color.app.backgroundSecondary.ignoresSafeArea())
            .navigationTitle("tab.charts.title")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await viewModel.start()
            }
            // C68 polish v1: mirror `HomeView`'s reactive base-currency
            // push. See `ChartsViewModel.updateBaseCurrency(_:)` for
            // why this is needed in addition to the init parameter.
            .onChange(of: baseCurrencyCode) { _, newCode in
                viewModel.updateBaseCurrency(newCode)
            }
            .onChange(of: TipsCenter.shared.generation) { _, generation in
                tipGroup = .charts(generation: generation)
            }
            .alert(
                "charts.error.fxOffline.title",
                isPresented: fxErrorBinding,
                presenting: viewModel.topLevelError
            ) { _ in
                Button("charts.error.dismiss", role: .cancel) {
                    viewModel.dismissTopLevelError()
                }
            } message: { _ in
                Text("charts.error.fxOffline.message")
            }
            .sheet(isPresented: $isPeriodSheetPresented) {
                ChartsPeriodSheet(
                    initialPeriod: viewModel.period,
                    registeredAt: viewModel.registeredAt,
                    now: viewModel.now(),
                    calendar: viewModel.calendar,
                    onApply: viewModel.setPeriod
                )
            }
            .sheet(isPresented: $isRecordsSheetPresented) {
                RecordsSheet(
                    viewModel: viewModel,
                    selectedItemID: selectedItemID,
                    entitlementsService: entitlementsService,
                    makeEditRecord: makeEditRecord
                )
            }
        }
    }

    // MARK: - Sticky chrome (Charts polish v2)

    /// Everything above the items list. Stays fixed at the top of
    /// the tab while the items list scrolls beneath it. Reading
    /// order top → bottom: filter chips → measure / chart type
    /// switchers → hero card (donut / bar carousel) → groupBy
    /// pill + counter.
    private var stickyChrome: some View {
        VStack(spacing: AppSpacing.md) {
            chipsRow
            switchersRow
            ChartsHeroCard(
                stats: viewModel.stats,
                previousStats: viewModel.previousStats,
                period: viewModel.period,
                prevNeighbour: prevCarouselNeighbour,
                nextNeighbour: nextCarouselNeighbour,
                chartType: viewModel.chartType,
                resolver: viewModel.filterDisplayResolver,
                isLoading: viewModel.isLoading,
                selectedItemID: $selectedItemID,
                lastPeriodChangeSource: $lastPeriodChangeSource,
                onCommitPeriod: { viewModel.setPeriod($0) },
                onTapRecordsBadge: { isRecordsSheetPresented = true }
            )
            groupByRow
        }
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, AppSpacing.md)
        .background(Color.app.backgroundSecondary)
    }

    /// Filter chips strip (period chip + removable filter chips).
    /// The period chip is visually distinct (chevron.down trailing)
    /// from the removable filter chips so the user can tell apart
    /// "open period sheet" from "remove this filter".
    private var chipsRow: some View {
        ChartsFilterChipsRow(
            periodPresentation: viewModel.periodChipPresentation,
            filters: viewModel.activeFilters,
            resolver: viewModel.filterDisplayResolver,
            onTapPeriod: { isPeriodSheetPresented = true },
            onRemove: viewModel.removeFilter,
            periodTip: tipGroup.currentTip as? ChartsPeriodTip
        )
    }

    /// D5 + C47 (polish v2.2 / C47 thread): measure switcher on
    /// the left, chart type switcher on the right of the same
    /// row. Two configuration axes share one row so the user
    /// sees both controls without paging between sheets — Apple
    /// Wallet Statements uses this Filter / Sort row pattern.
    /// Both are `.iconOnly` segmented controls; SwiftUI shrinks
    /// them gracefully on small phones without spilling.
    private var switchersRow: some View {
        HStack(spacing: AppSpacing.md) {
            ChartsMeasureSwitcher(
                measure: Binding(
                    get: { viewModel.measure },
                    set: { viewModel.setMeasure($0) }
                )
            )
            ChartsChartTypeSwitcher(
                chartType: Binding(
                    get: { viewModel.chartType },
                    set: { viewModel.setChartType($0) }
                )
            )
            .frame(maxWidth: 96)
        }
        .coffeeTip(tipGroup.currentTip as? ChartsSwitchersTip, arrowEdge: .top)
        .padding(.horizontal, AppSpacing.lg)
    }

    /// D8 (polish v2.2): GroupBy pill on the left, tertiary
    /// counter on the right ("8 видов кофе" / "8 coffee types").
    /// The counter answers "how many groups am I looking at?"
    /// without claiming the same prominence as the picker.
    private var groupByRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            ChartsGroupBySelector(
                groupBy: viewModel.groupBy,
                availableGroupBys: viewModel.availableGroupBys,
                onSelect: { _ = viewModel.setGroupBy($0) }
            )
            .coffeeTip(tipGroup.currentTip as? ChartsGroupByTip, arrowEdge: .top)
            Spacer(minLength: AppSpacing.xs)
            if !viewModel.stats.items.isEmpty {
                Text(groupCounterKey(
                    groupBy: viewModel.groupBy,
                    count: viewModel.stats.items.count
                ))
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .accessibilityLabel(Text(groupCounterKey(
                        groupBy: viewModel.groupBy,
                        count: viewModel.stats.items.count
                    )))
            }
        }
        .padding(.horizontal, AppSpacing.lg)
    }

    // MARK: - Carousel neighbour wiring (C48 polish v1)

    /// Left peek-page in the chart-only carousel inside
    /// `ChartsHeroCard`. Sourced from
    /// `viewModel.previousStats` — already computed every
    /// `recompute()` for the delta tag, so the carousel costs
    /// nothing extra here. `nil` ⇒ no left neighbour
    /// (e.g. `.allTime`, or a period that bottoms out at
    /// `registeredAt`).
    private var prevCarouselNeighbour: ChartsCarouselNeighbour? {
        guard let prev = viewModel.period.previous(
            now: viewModel.now(),
            registeredAt: viewModel.registeredAt,
            calendar: viewModel.calendar
        ),
              let prevStats = viewModel.previousStats else { return nil }
        return ChartsCarouselNeighbour(period: prev, stats: prevStats)
    }

    /// Right peek-page in the carousel. `nil` when we're already
    /// at "now" (`.thisMonth` / `.thisWeek` / `.thisYear`) or
    /// `.allTime` — `viewModel.nextStats` is `nil` in both cases.
    private var nextCarouselNeighbour: ChartsCarouselNeighbour? {
        guard let next = viewModel.period.next(
            now: viewModel.now(),
            registeredAt: viewModel.registeredAt,
            calendar: viewModel.calendar
        ),
              let nextStats = viewModel.nextStats else { return nil }
        return ChartsCarouselNeighbour(period: next, stats: nextStats)
    }

    // MARK: - Period cross-fade

    /// Two-step alpha animation: drop to 0.45 over ~120 ms, then
    /// climb back to 1.0 over ~250 ms. Reads as a soft blink — the
    /// numbers and donut "refresh" without disappearing.
    ///
    /// **C48 — Fork 3 (b):** swipe-driven period commits skip the
    /// fade entirely. The swipe itself is the user's motion cue;
    /// stacking a fade on top reads as a smudged second
    /// animation. After consuming the source we reset it to
    /// `.external` so the next non-swipe commit (period sheet
    /// apply, programmatic reset) gets the fade back.
    private func runPeriodCrossfade() {
        defer { lastPeriodChangeSource = .external }
        guard lastPeriodChangeSource != .swipe else { return }
        withAnimation(.easeOut(duration: 0.12)) {
            contentCrossfade = 0.45
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            withAnimation(.easeInOut(duration: 0.25)) {
                contentCrossfade = 1.0
            }
        }
    }

    // MARK: - Counter helper

    /// Picks the per-axis plural counter key. Pure mapping — kept
    /// in the view because the noun phrasing is presentation-only
    /// (Domain stays unaware of English / Russian noun cases).
    private func groupCounterKey(groupBy: ChartsGroupBy, count: Int) -> LocalizedStringKey {
        switch groupBy {
        case .drinkType: return "charts.groupBy.counter.drinkType \(count)"
        case .country:   return "charts.groupBy.counter.country \(count)"
        case .city:      return "charts.groupBy.counter.city \(count)"
        }
    }

    // MARK: - Helpers

    /// Surfaces the FX offline banner via the standard SwiftUI alert
    /// API — mapping the `topLevelError?` to a presentation `Bool`.
    /// Other error variants (`offline` / `permissionDenied`) don't
    /// fire today (records observation has no failure surface in
    /// the mock layer), but the alert binding is structured so
    /// adding a `.charts.error.offline.title` localisation in C48
    /// is a one-line change.
    private var fxErrorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.topLevelError == .fxOffline },
            set: { isPresented in
                if !isPresented { viewModel.dismissTopLevelError() }
            }
        )
    }
}


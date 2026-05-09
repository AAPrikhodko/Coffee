import SwiftUI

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

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(
                    spacing: AppSpacing.lg,
                    pinnedViews: [.sectionHeaders]
                ) {
                    Section {
                        scrollBody
                            .padding(.bottom, AppSpacing.xxl)
                            .opacity(contentCrossfade)
                            .onChange(of: viewModel.period) { _, _ in
                                runPeriodCrossfade()
                            }
                    } header: {
                        stickyHeader
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color.app.backgroundSecondary)
            .navigationTitle("tab.charts.title")
            .navigationBarTitleDisplayMode(.large)
            .task {
                await viewModel.start()
            }
            .refreshable {
                await viewModel.refreshFXSnapshot()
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
                    entitlementsService: entitlementsService
                )
            }
        }
    }

    // MARK: - Sticky header

    /// Always present in C46 — the period chip pins on top so it's
    /// reachable even after the user scrolls past the chart card.
    /// The chip is visually distinct (chevron.down trailing) from
    /// the removable filter chips that follow it.
    private var stickyHeader: some View {
        ChartsFilterChipsRow(
            periodPresentation: viewModel.periodChipPresentation,
            filters: viewModel.activeFilters,
            resolver: viewModel.filterDisplayResolver,
            onTapPeriod: { isPeriodSheetPresented = true },
            onRemove: viewModel.removeFilter
        )
        .padding(.vertical, AppSpacing.sm)
        .background(.bar)
        .overlay(alignment: .bottom) {
            AppDivider()
        }
    }

    // MARK: - Scroll content

    @ViewBuilder
    private var scrollBody: some View {
        VStack(spacing: AppSpacing.lg) {
            // D5 (polish v2.2): measure switcher moves **above** the
            // hero card. Reading order top-to-bottom now matches
            // user intent — pick what to look at first, then see
            // the number. Apple Stocks / Health follow the same
            // pattern (segment header, then chart).
            //
            // **C47:** chart-type switcher (Pie / Bar) sits in the
            // same row to the right of the measure switcher.
            // Two configuration axes share one row, separated by a
            // fixed flexible gap — Apple Wallet Statements does
            // the same with Filter / Sort. Both are `.iconOnly`
            // segmented controls; on small phones SwiftUI shrinks
            // them gracefully without spilling a row.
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
            .padding(.horizontal, AppSpacing.lg)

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

            // D8 (polish v2.2): GroupBy pill stays on the left, with
            // a `Spacer` and a tertiary counter on the right ("8
            // видов кофе" / "8 coffee types"). The counter answers
            // "how many groups am I looking at?" without claiming
            // the same prominence as the picker.
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                ChartsGroupBySelector(
                    groupBy: viewModel.groupBy,
                    availableGroupBys: viewModel.availableGroupBys,
                    onSelect: { _ = viewModel.setGroupBy($0) }
                )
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
        }
        .padding(.top, AppSpacing.sm)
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


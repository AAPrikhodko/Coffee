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

    /// Period sheet (C44) presentation flag. Lives on the view because
    /// it's a pure UI affordance — the view-model has no business
    /// knowing whether a modal is on screen, only what `period` value
    /// the user committed to. Tapping the period chip in the filter
    /// strip sets this `true`; sheet's `onApply` calls
    /// `viewModel.setPeriod(...)`.
    @State private var isPeriodSheetPresented: Bool = false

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
            ChartsHeroCard(
                stats: viewModel.stats,
                previousStats: viewModel.previousStats,
                previousPeriodPresentation: viewModel.previousPeriodChipPresentation,
                resolver: viewModel.filterDisplayResolver,
                isLoading: viewModel.isLoading
            )

            ChartsMeasureSwitcher(
                measure: Binding(
                    get: { viewModel.measure },
                    set: { viewModel.setMeasure($0) }
                )
            )
            .padding(.horizontal, AppSpacing.lg)

            ChartsGroupBySelector(
                groupBy: viewModel.groupBy,
                availableGroupBys: viewModel.availableGroupBys,
                onSelect: { _ = viewModel.setGroupBy($0) }
            )
            .padding(.horizontal, AppSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)

            ChartsItemListSection(
                items: viewModel.stats.items,
                measure: viewModel.stats.measure,
                baseCurrencyCode: viewModel.stats.baseCurrencyCode,
                groupBy: viewModel.stats.groupBy,
                activeFilters: viewModel.activeFilters,
                isChainExhausted: viewModel.availableGroupBys.isEmpty,
                resolver: viewModel.filterDisplayResolver,
                onApplyFilter: viewModel.applyFilter,
                onClearFilters: viewModel.clearFilters,
                // C49: wire to a `RecordsSheet` presentation flag.
                onViewAllRecords: nil
            )
        }
        .padding(.top, AppSpacing.sm)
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


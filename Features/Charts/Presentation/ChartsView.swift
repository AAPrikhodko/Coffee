import SwiftUI

/// Top-level Charts tab.
///
/// In **C43** this is the structural skeleton: sticky filter chips
/// row, scrolling content with the period nav header, the chart
/// card frame (with edge-peek), the hero info, and the measure
/// switcher. Real chart visualisation arrives in C45 (donut), C46
/// (bar), and the per-row drill-down list lands in C47.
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
    /// the user committed to. Tapping the chip in the nav header sets
    /// this `true`; sheet's `onApply` calls `viewModel.setPeriod(...)`.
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

    @ViewBuilder
    private var stickyHeader: some View {
        if viewModel.activeFilters.isEmpty {
            // Strip is invisible when there's nothing to show, but
            // we still reserve a 0-height slot so the LazyVStack
            // accounting stays consistent.
            EmptyView()
        } else {
            ChartsFilterChipsRow(
                filters: viewModel.activeFilters,
                resolver: viewModel.filterDisplayResolver,
                onRemove: viewModel.removeFilter
            )
            .padding(.vertical, AppSpacing.sm)
            .background(.bar)
            .overlay(alignment: .bottom) {
                AppDivider()
            }
        }
    }

    // MARK: - Scroll content

    @ViewBuilder
    private var scrollBody: some View {
        VStack(spacing: AppSpacing.lg) {
            ChartsPeriodNavHeader(
                presentation: viewModel.periodChipPresentation,
                canGoPrev: viewModel.canGoToPreviousPeriod,
                canGoNext: viewModel.canGoToNextPeriod,
                onPrev: viewModel.goToPreviousPeriod,
                onNext: viewModel.goToNextPeriod,
                onTapTitle: {
                    isPeriodSheetPresented = true
                }
            )

            ChartsHeroCard(
                stats: viewModel.stats,
                previousStats: viewModel.previousStats,
                previousPeriodPresentation: viewModel.previousPeriodChipPresentation,
                resolver: viewModel.filterDisplayResolver,
                isLoading: viewModel.isLoading,
                canGoPrev: viewModel.canGoToPreviousPeriod,
                canGoNext: viewModel.canGoToNextPeriod
            )

            ChartsMeasureSwitcher(
                measure: Binding(
                    get: { viewModel.measure },
                    set: { viewModel.setMeasure($0) }
                )
            )
            .padding(.horizontal, AppSpacing.lg)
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


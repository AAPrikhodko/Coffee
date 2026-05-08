import SwiftUI

/// Period carousel (C48) wrapping the hero card.
///
/// Wraps **up to three** `ChartsHeroCard` pages — `previous`,
/// `current`, `next` — and lets the user swipe between them. Snapping
/// to a non-centre page commits to the view-model via
/// `setPeriod(...)`; the VM then emits a fresh trio (the page that
/// was swiped to becomes the new centre) and the carousel
/// re-centres without animation so the user keeps seeing the same
/// chart they just landed on.
///
/// Two layout modes
/// ----------------
///
/// The carousel reads `viewModel.chartType` and renders one of two
/// scroll configurations:
///
/// 1. **Donut (edge-peek).** `.contentMargins(.horizontal, 28)` plus
///    `viewAligned` snap behaviour. Each page is `containerRelativeFrame(.horizontal, count: 1, spacing: AppSpacing.md)`.
///    User sees ~28pt of the prev/next card at the edges — the
///    classic Apple Wallet / Stocks watchlist pattern.
/// 2. **Bar (page-style).** `.scrollTargetBehavior(.paging)` with
///    zero margins; each page fills the full width. Edge-peek of
///    horizontal bars reads as "half-cut bars" which Apple's own
///    apps avoid (Health Activity, Steps, etc. all use page-style
///    swipe). A small page-indicator dot strip below the cards
///    replaces the implicit peek affordance.
///
/// Why no `shifted(by:)` helper
/// ----------------------------
///
/// The page array is built straight from `period.previous(...)` and
/// `period.next(...)`, both pure methods that already gate on
/// `registeredAt` and `now`. No new domain primitive is required for
/// the carousel — it composes existing ones.
///
/// Why three pages, not infinite
/// -----------------------------
///
/// Spec calls for "prev / current / next". With three slots the
/// recompute pressure stays bounded (at most 2 extra
/// `ChartsStats.compute(...)` calls per period change), and the
/// "swipe to commit and re-centre" pattern keeps neighbours fresh
/// — the user never runs out of slides because the array
/// regenerates after every `setPeriod`.
struct ChartsHeroCarousel: View {

    @Bindable var viewModel: ChartsViewModel

    /// Source of the most recent period change. The view-level
    /// `runPeriodCrossfade()` in `ChartsView` reads this on
    /// `period`-change to decide whether to fire (period sheet,
    /// chevron) or skip (carousel swipe — the swipe **is** the
    /// motion cue).
    @Binding var lastPeriodChangeSource: ChartsPeriodChangeSource

    /// Donut sector ↔ list-row selection lifted from `ChartsView`
    /// so the centre `ChartsHeroCard` can drive selection in
    /// lock-step with the drill-down list below.
    @Binding var selectedItemID: String?

    /// Tracks the page the scroll view considers "current". Drives
    /// the bidirectional `onChange` plumbing — when the user
    /// settles on a non-centre page we commit to the VM, and when
    /// the VM-side `period` changes (period sheet, future
    /// chevrons) we yank the position back to centre without
    /// animating.
    @State private var scrollID: ChartsPeriod?

    /// Latches `true` until the very first `viewModel.period` lands
    /// in `scrollID`. Without this latch the very first VM emission
    /// would be misread as an "external" period change and fire
    /// the cross-fade on app start, which is exactly the wrong
    /// time for it.
    @State private var didInitialiseScrollID = false

    var body: some View {
        // The two layout branches sit at the same structural level
        // so SwiftUI sees them as separate views during diff —
        // chartType-flip animations are managed by the inner
        // `ChartsHeroCard.chartRegion` cross-fade, while the
        // outer scroll container reflows in one frame.
        ZStack {
            if viewModel.chartType == .donut {
                donutCarousel
            } else {
                barCarousel
            }
        }
        .onAppear {
            if !didInitialiseScrollID {
                scrollID = viewModel.period
                didInitialiseScrollID = true
            }
        }
        .onChange(of: viewModel.period) { _, newPeriod in
            // VM-driven period change (period sheet apply, the
            // future chevrons in the empty state, etc.). Yank the
            // scroll position back to centre **without animating**
            // — otherwise the carousel would slide visibly while
            // the underlying content also re-renders, doubling the
            // motion. `Transaction(animation: nil)` is the SwiftUI
            // canon for "apply this state mutation without the
            // ambient animation context".
            withTransaction(Transaction(animation: nil)) {
                scrollID = newPeriod
            }
        }
        .onChange(of: scrollID) { _, newID in
            handleScrollIDChange(newID)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("charts.carousel.accessibilityLabel"))
        .accessibilityHint(Text("charts.carousel.accessibilityHint"))
    }

    // MARK: - Page array

    /// All pages currently materialisable around `viewModel.period`.
    /// One to three entries — never empty (the centre page is
    /// always present).
    private var pages: [Page] {
        var result: [Page] = []
        let now = viewModel.now()
        if let prev = viewModel.period.previous(
            now: now,
            registeredAt: viewModel.registeredAt,
            calendar: viewModel.calendar
        ) {
            let pair = viewModel.pageStats(for: prev)
            result.append(Page(period: prev, stats: pair.stats, previousStats: pair.previousStats))
        }
        result.append(Page(
            period: viewModel.period,
            stats: viewModel.stats,
            previousStats: viewModel.previousStats
        ))
        if let next = viewModel.period.next(
            now: now,
            registeredAt: viewModel.registeredAt,
            calendar: viewModel.calendar
        ),
           let nextStats = viewModel.nextStats {
            // For the right-hand neighbour the "previous" delta
            // base is the current centre's stats — we already
            // have those without an extra compute pass.
            result.append(Page(
                period: next,
                stats: nextStats,
                previousStats: viewModel.stats
            ))
        }
        return result
    }

    // MARK: - Donut layout (edge-peek)

    @ViewBuilder
    private var donutCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: AppSpacing.md) {
                ForEach(pages) { page in
                    pageView(for: page)
                        .containerRelativeFrame(
                            .horizontal,
                            count: 1,
                            spacing: AppSpacing.md
                        )
                        .id(page.period)
                }
            }
            .scrollTargetLayout()
        }
        // 28pt tails on each side: enough to let the prev/next
        // card surface (`surfaceRaised` + 0.5pt stroke) read as
        // "another card lives here", with a sliver of donut ring
        // poking through. Same scale Apple uses on the Wallet
        // pass-stack peek.
        .contentMargins(.horizontal, 28, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $scrollID)
    }

    // MARK: - Bar layout (page-style)

    @ViewBuilder
    private var barCarousel: some View {
        VStack(spacing: AppSpacing.sm) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(pages) { page in
                        pageView(for: page)
                            .containerRelativeFrame(.horizontal)
                            .id(page.period)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrollID)

            // Dots only render in bar mode — donut's peek is the
            // affordance there. Hidden when there's only one
            // page (no neighbours to swipe to).
            if pages.count > 1 {
                ChartsCarouselPageIndicator(
                    activePeriod: viewModel.period,
                    pages: pages.map(\.period)
                )
                .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Single page

    /// One slot in the carousel. Only the centre page receives the
    /// donut-tap selection binding — the neighbours are read-only
    /// previews of the chart shape, with their own dimmed
    /// selection state (always `nil`). Tapping a non-centre
    /// donut sector would otherwise commit a selection that
    /// belongs to a different period.
    @ViewBuilder
    private func pageView(for page: Page) -> some View {
        let isCentre = page.period == viewModel.period
        ChartsHeroCard(
            stats: page.stats,
            previousStats: page.previousStats,
            period: page.period,
            chartType: viewModel.chartType,
            resolver: viewModel.filterDisplayResolver,
            isLoading: viewModel.isLoading,
            selectedItemID: isCentre ? $selectedItemID : .constant(nil),
            locale: .current
        )
        // Slight dim on neighbours: tells the user "you're
        // hovering over the centre, the side cards aren't
        // active". 1.0 vs 0.65 — strong enough to read as
        // inactive without losing legibility, in line with
        // Apple Wallet pass-stack rendering.
        .opacity(isCentre ? 1.0 : 0.65)
        .animation(.easeInOut(duration: 0.2), value: isCentre)
    }

    // MARK: - Scroll → VM commit

    /// Commits to the VM when the user settles on a neighbouring
    /// page. We **must** ignore changes that came from our own
    /// `onChange(of: viewModel.period)` re-centre (where
    /// `newID == viewModel.period` already), otherwise we'd
    /// recurse forever.
    ///
    /// **Side-effect:** also stamps `lastPeriodChangeSource =
    /// .swipe` so the parent view-level cross-fade can suppress
    /// itself for swipe-driven changes — see
    /// `ChartsView.runPeriodCrossfade()`.
    private func handleScrollIDChange(_ newID: ChartsPeriod?) {
        guard let newID, newID != viewModel.period else { return }
        lastPeriodChangeSource = .swipe
        viewModel.setPeriod(newID)
    }

    // MARK: - Page model

    /// Lightweight value-type carrying everything a single page
    /// needs to render. Identifying on `period` keeps the
    /// `ForEach(\.id, …)` stable across recomputes — when the
    /// VM emits a new trio after settle, the centre page's id
    /// matches the previously-swiped-to neighbour's id, so
    /// SwiftUI keeps the same view alive (no flicker).
    fileprivate struct Page: Identifiable, Equatable {
        let period: ChartsPeriod
        let stats: ChartsStats
        let previousStats: ChartsStats?
        var id: ChartsPeriod { period }
    }
}

// MARK: - Period change source

/// What triggered the most recent `ChartsViewModel.period` change.
/// Exposed at module level so `ChartsView`'s cross-fade decision
/// (suppress on swipe, fire on external commit) is one tiny
/// state-machine, not a big mess of conditional flags.
public enum ChartsPeriodChangeSource: Equatable, Sendable {
    /// Period sheet apply, programmatic resets, future chevrons.
    /// The view should fire its content cross-fade — no other
    /// motion is happening.
    case external
    /// Carousel swipe settle. The swipe itself is the motion cue;
    /// the cross-fade should stay quiet to avoid double-animation.
    case swipe
}

// MARK: - Page indicator

/// Compact dot strip used in **bar mode only**. One dot per
/// available page, the active one solid `brandPrimary`, the
/// others muted `textTertiary` at low opacity. No animation —
/// the dot count animates implicitly through SwiftUI's identity
/// diff when `pages` shrinks/grows at boundaries.
private struct ChartsCarouselPageIndicator: View {

    let activePeriod: ChartsPeriod
    let pages: [ChartsPeriod]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(pages, id: \.self) { period in
                Circle()
                    .fill(period == activePeriod
                          ? Color.app.brandPrimary
                          : Color.app.textTertiary.opacity(0.35))
                    .frame(width: 6, height: 6)
            }
        }
        .padding(.top, 2)
    }
}

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Hero card hosting the donut + headline stats.
///
/// v5 layout (post manual-smoke after C45)
/// ---------------------------------------
///
/// The first cut put the big value inside the donut hole. Manual
/// smoke flagged two issues: too much info competing for the centre
/// (number + measure subtitle + delta-line + record count), and the
/// `chartAngleSelection` API only kept the selected sector while a
/// finger was held — a tap looked like nothing happened.
///
/// v5 splits the hero into two regions:
///
/// ```
/// +-----------------------------------------+
/// | 52 768 R   [up 10 200 R]            6 |   <- header row
/// | Spent                                   |   <- subtitle
/// |                                         |
/// |                /---donut---\            |   <- donut, centred
/// |               (              )          |
/// |                \-----------/            |
/// +-----------------------------------------+
/// ```
///
/// - **Top-left** — big rounded number + small soft delta tag (vs
///   the previous period) on the same line; measure subtitle on the
///   next line. Selecting a donut sector swaps this block to the
///   per-sector value + "Espresso · 21 %"; the delta tag hides
///   (per-sector vs prev-period would be a different agg, not
///   computed here).
/// - **Top-right** — compact records-count badge. Tappable
///   expansion ("show me the 6 records") is left as a future hook;
///   v5 just exposes the count for context.
/// - **Centre/bottom** — donut chart. Centre stays empty so the
///   ring breathes; sector-tap works in v5 thanks to the new
///   `chartOverlay + onTapGesture` path inside `ChartsDonutChart`.
///
/// In **C46** the period nav was folded into the filter chip strip
/// (period is now the first, non-removable chip).
///
/// **C48 polish v1 — chart-only carousel.** The first C48 cut wrapped
/// the entire heroCard in a `ScrollView` with `.contentMargins(28)`,
/// which both narrowed the card (the `[6 записей]` badge stopped
/// fitting on one line) and slid the **whole** card on swipe. Manual
/// smoke pushed back: the user expected a static card whose chart
/// region scrolls internally, with a sliver of the neighbouring
/// donut peeking *inside* the chart-area on the right/left. Apple
/// Health Activity's day strip is the canonical reference: card
/// frame stays put, only the rings + axis labels animate.
///
/// We honoured the request:
///
/// - Card frame, padding, header row, list below — all static.
/// - The `chartRegion` hosts a horizontal `ScrollView` of just the
///   bare donut/bar visualisations for `prev / centre / next`. With
///   `.contentMargins(.horizontal, 28, for: .scrollContent)` in
///   donut mode, ~28pt of the adjacent donut's outer ring is
///   visible at each edge of the chart region — the "хвост" the
///   user asked for. Bar mode keeps page-style snapping (peek would
///   read as half-cut bars); a tiny dot strip below the chart area
///   replaces the peek affordance.
/// - Header values (big number, delta tag, records badge) bind to
///   the **centre** stats and re-render after `setPeriod` settles.
///   Numeric tick-up animations (`.contentTransition(.numericText)`)
///   make the snap visually "land" — Apple Stocks pattern.
struct ChartsHeroCard: View {

    let stats: ChartsStats
    let previousStats: ChartsStats?
    let period: ChartsPeriod
    /// **C48 polish v1:** stats for `period.previous(...)`, when the
    /// VM has them ready (`viewModel.previousStats`). Drives the
    /// left peek page in donut mode and the left page-1 in bar
    /// mode. `nil` ⇒ no left neighbour (e.g. `.allTime`).
    let prevNeighbour: ChartsCarouselNeighbour?
    /// **C48 polish v1:** stats for `period.next(...)`. `nil` when
    /// we're already at "now" or `.allTime`.
    let nextNeighbour: ChartsCarouselNeighbour?
    /// Active chart visualisation. Donut is the legacy default;
    /// bar is the C47 alternative. Drives the `chartRegion`
    /// branching plus the cross-fade between the two visualisers.
    let chartType: ChartsChartType
    let resolver: ChartsFilterDisplayResolver
    let isLoading: Bool
    let locale: Locale

    /// **D11 (polish v2.2):** selection is owned by the parent
    /// (`ChartsView`) so the list section can also highlight the
    /// matching row. The hero used to keep this as private
    /// `@State`; lifting it lets the donut tap drive both chart
    /// + list visually in lock-step.
    @Binding var selectedItemID: String?

    /// **C48 polish v1 — Fork 3 (b):** stamped to `.swipe` by the
    /// internal carousel right before committing to
    /// `onCommitPeriod`, so the parent view can suppress its
    /// content cross-fade for swipe-driven changes (the swipe
    /// itself is the motion cue) and keep the fade for sheet /
    /// programmatic period commits.
    @Binding var lastPeriodChangeSource: ChartsPeriodChangeSource

    /// **C48:** invoked when the carousel settles on a neighbour
    /// page. Wired to `viewModel.setPeriod(_:)` upstream.
    let onCommitPeriod: (ChartsPeriod) -> Void

    /// **C49:** invoked when the user taps the records-count badge
    /// in the top-right corner. Wired to `ChartsView`'s
    /// `isRecordsSheetPresented` flag — opens `RecordsSheet`.
    /// Optional so previews / reduced-feature contexts can omit
    /// it (the badge falls back to a non-tappable label).
    let onTapRecordsBadge: (() -> Void)?

    /// **v2.3:** local presentation flag for the delta-explainer
    /// sheet. Tap on the soft delta tag flips it `true`.
    @State private var isDeltaInfoSheetPresented: Bool = false

    /// **C48 polish v1:** identity of the page the chart-region
    /// scroll view considers "current". Bidirectional sync with
    /// `period`: settle on a non-centre page commits via
    /// `onCommitPeriod`; `period`-side changes (period sheet
    /// apply, future chevrons) yank the position back to centre
    /// inside a `Transaction(animation: nil)` so the swap reads
    /// as instantaneous.
    @State private var scrollID: ChartsPeriod?

    /// Page the scroll view is landing on right now. Leads `period`,
    /// which only commits once the scroll is at rest; page dimming and
    /// the dots follow this so they don't take a second step after the
    /// swipe has visibly finished.
    private var visiblePeriod: ChartsPeriod { scrollID ?? period }

    init(
        stats: ChartsStats,
        previousStats: ChartsStats?,
        period: ChartsPeriod,
        prevNeighbour: ChartsCarouselNeighbour? = nil,
        nextNeighbour: ChartsCarouselNeighbour? = nil,
        chartType: ChartsChartType,
        resolver: ChartsFilterDisplayResolver,
        isLoading: Bool,
        selectedItemID: Binding<String?>,
        lastPeriodChangeSource: Binding<ChartsPeriodChangeSource> = .constant(.external),
        onCommitPeriod: @escaping (ChartsPeriod) -> Void = { _ in },
        onTapRecordsBadge: (() -> Void)? = nil,
        locale: Locale = .current
    ) {
        self.stats = stats
        self.previousStats = previousStats
        self.period = period
        self.prevNeighbour = prevNeighbour
        self.nextNeighbour = nextNeighbour
        self.chartType = chartType
        self.resolver = resolver
        self.isLoading = isLoading
        self._selectedItemID = selectedItemID
        self._lastPeriodChangeSource = lastPeriodChangeSource
        self.onCommitPeriod = onCommitPeriod
        self.onTapRecordsBadge = onTapRecordsBadge
        self.locale = locale
    }

    var body: some View {
        heroCard
            // D3 (polish v2.2): drop card horizontal padding from
            // `lg` (16pt) to `md` (12pt) so the donut breathes —
            // gives ~+8pt diameter on iPhone 17 Pro without
            // moving anything else.
            .padding(.horizontal, AppSpacing.md)
    }

    // MARK: - Card

    /// A page draws its chart iff there are items and a non-zero
    /// total — donut and bar both need positive values. Otherwise the
    /// page shows a quiet "no data" placeholder.
    static func hasChart(_ stats: ChartsStats) -> Bool {
        !stats.items.isEmpty && stats.totalValue > 0
    }

    private var selectedItem: ChartsGroupItem? {
        guard let selectedItemID else { return nil }
        return stats.items.first(where: { $0.id == selectedItemID })
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: chartType == .bar ? AppSpacing.md : AppSpacing.sm) {
            headerRow
            // **C47 polish v1:** in bar mode the topmost bar sits
            // a hair under the hero text and they read as one
            // visual block — manual smoke caught it. A 0.5-opacity
            // hairline plus a slightly bigger spacing (`md` vs
            // `sm`) gives the bars their own "chart canvas"
            // without claiming the noise of a full divider. Donut
            // doesn't need it: the empty plot-frame between the
            // header and the ring already separates them.
            if chartType == .bar {
                AppDivider()
                    .opacity(0.5)
                    .transition(.opacity)
            }
            chartRegion
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(AppSpacing.lg)
        .frame(height: cardHeight)
        .animation(.smooth(duration: 0.3), value: cardHeight)
        .frame(maxWidth: .infinity)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .appShadow(.soft)
        .onChange(of: stats.items.map(\.id)) { _, newIDs in
            if let id = selectedItemID, !newIDs.contains(id) {
                selectedItemID = nil
            }
        }
        .sheet(isPresented: $isDeltaInfoSheetPresented) {
            if let info = absoluteDeltaInfo {
                ChartsDeltaInfoSheet(
                    measure: stats.measure,
                    direction: info.direction,
                    period: period,
                    absoluteValueText: info.display.value,
                    absoluteSuffixText: info.display.unitSuffix,
                    onDismiss: { isDeltaInfoSheetPresented = false }
                )
            }
        }
    }

    /// **C47 (Fork 7):** card height depends on chart type. Donut
    /// always wants the same square-ish circle; bar grows by item
    /// count (one row per item) so 8 drink types breathe and
    /// 2 cities don't waste a half-screen of empty card.
    ///
    /// Min 200pt covers header + small chart, max 320pt prevents
    /// the card from dominating the screen even with the longest
    /// list. Item-row rate is ~26pt, calibrated so 6 items land
    /// near the 240pt donut height (visual continuity when
    /// flipping types with mid-sized data).
    private var cardHeight: CGFloat {
        switch chartType {
        case .donut:
            return 240
        case .bar:
            let itemCount = max(stats.items.count, 1)
            let computed = 120 + CGFloat(itemCount) * 26
            return min(max(computed, 200), 320)
        }
    }

    @ViewBuilder
    private var headerRow: some View {
        HStack(alignment: .top, spacing: AppSpacing.sm) {
            topLeftBlock
                .layoutPriority(1)
            Spacer(minLength: AppSpacing.xs)
            topRightBadge
        }
    }

    /// **C47 polish v1 + C48 polish v1:** chart region branches
    /// structurally — loading skeleton / empty placeholder /
    /// chart carousel — at the same level so SwiftUI sees a real
    /// insert/remove on chart-type or load-state flips.
    ///
    /// Branch order:
    ///
    /// 1. `isLoading` wins — skeleton over everything else.
    /// 2. Otherwise → `chartCarousel`: a horizontal scroll of
    ///    bare donut/bar visualisations covering 1–3 pages
    ///    (`prev / centre / next`). Layout config branches by
    ///    `chartType` inside the carousel. An empty period is a
    ///    placeholder *page*, not a replacement for the carousel —
    ///    otherwise swiping onto it left nothing to swipe back with.
    @ViewBuilder
    private var chartRegion: some View {
        ZStack {
            if isLoading {
                loadingPlaceholder
                    .transition(.opacity)
            } else {
                chartCarousel
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: chartType)
        .animation(.easeInOut(duration: 0.25), value: isLoading)
    }

    // MARK: - Chart carousel (C48 polish v1)

    /// All carousel pages currently materialisable around the
    /// centre period. 1–3 entries — never empty (centre is always
    /// present).
    private var carouselPages: [ChartsCarouselNeighbour] {
        var result: [ChartsCarouselNeighbour] = []
        if let prev = prevNeighbour { result.append(prev) }
        result.append(ChartsCarouselNeighbour(period: period, stats: stats))
        if let next = nextNeighbour { result.append(next) }
        return result
    }

    /// Carousel itself. In donut mode renders a `viewAligned`
    /// scroll with 28pt content margins so neighbouring donuts
    /// peek inside the chart-area; in bar mode renders a
    /// page-style scroll without margins (peek of horizontal bars
    /// reads as half-cut categories — Apple Health Activity
    /// avoids it for the same reason). Both modes share the dot
    /// strip below so switching chart type doesn't change the
    /// affordance.
    private var chartCarousel: some View {
        VStack(spacing: 6) {
            switch chartType {
            case .donut:
                donutCarousel
            case .bar:
                barCarousel
            }
            if carouselPages.count > 1 {
                ChartsCarouselPageIndicator(
                    activePeriod: visiblePeriod,
                    pages: carouselPages.map(\.period)
                )
                .accessibilityHidden(true)
            }
        }
    }

    /// **C48 polish v1.1 (peek-fix).** The first cut leaned on
    /// `containerRelativeFrame(count: 1, span: 1)` + a 28pt
    /// `.contentMargins`, expecting the contentMargin to inset
    /// the page enough that the neighbouring donut would peek
    /// at rest. It didn't: `containerRelativeFrame(count: 1, span: 1)`
    /// gives each page **exactly the inset width**, so the
    /// neighbour starts at `pageWidth + spacing` past the right
    /// edge of the inset region — fully off-screen at rest. The
    /// neighbour only became visible during a drag (when the
    /// scroll offset shifted) and disappeared again on settle.
    ///
    /// The fix uses an explicit, geometry-driven page width:
    ///
    /// - `peekAmount` (36pt) — the breathing space we reserve on
    ///   each side of the centre page, applied as
    ///   `.contentMargins(.horizontal, peek, for: .scrollContent)`.
    /// - Each page's `.frame(width: containerWidth - 2 × peek)`
    ///   so the centre page is **narrower than the inset** by
    ///   `2 × peek`.
    /// - `HStack(spacing: AppSpacing.sm)` (8pt) leaves a hairline
    ///   gap between donuts so they don't fuse during a drag.
    /// - **Net visible peek = peek − spacing = 36 − 8 = 28pt** of
    ///   the neighbouring donut's outer ring at each edge. Same
    ///   28pt the original C48 design called for, now actually
    ///   showing at rest.
    ///
    /// **C48 polish v1.2 (LazyHStack + chart stretch).** Manual
    /// smoke v1.1 still showed **no** peek at rest even after clean
    /// rebuild; the tail only appeared mid-drag. Root cause:
    /// `LazyHStack` defers layout for children it considers outside
    /// the scroll viewport — with `viewAligned` + contentMargins
    /// the off-axis siblings were not realised until a gesture
    /// shifted `contentOffset`. **Fix:** `LazyHStack` → `HStack`
    /// (max three pages — trivial eager cost). Second issue from
    /// the same screenshot: the donut read **undersized** inside a
    /// wide page — `Swift Charts` was not expanding to the proposed
    /// `frame(width:)`. `ChartsDonutChart` inside `chartView(for:)`
    /// now gets `.frame(maxWidth:.infinity, maxHeight:.infinity)` in
    /// donut mode so the ring uses `min(width, height)` of the cell.
    @ViewBuilder
    private var donutCarousel: some View {
        GeometryReader { geo in
            let peek: CGFloat = 36
            let interPageSpacing: CGFloat = AppSpacing.sm
            let pageWidth = max(geo.size.width - 2 * peek, 0)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: interPageSpacing) {
                    ForEach(carouselPages) { page in
                        chartView(for: page)
                            .frame(width: pageWidth, height: max(geo.size.height, 1))
                            .id(page.period)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, peek, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $scrollID)
            .modifier(ChartCarouselScrollSync(
                period: period,
                scrollID: $scrollID,
                lastPeriodChangeSource: $lastPeriodChangeSource,
                onCommitPeriod: onCommitPeriod
            ))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("charts.carousel.accessibilityLabel"))
            .accessibilityHint(Text("charts.carousel.accessibilityHint"))
        }
    }

    /// **C110:** pages get an explicit width *and* height. With
    /// `containerRelativeFrame(.horizontal)` alone the bar chart got no
    /// height proposal inside the horizontal scroll and collapsed to an
    /// empty strip — the same trap the donut carousel already avoids.
    @ViewBuilder
    private var barCarousel: some View {
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(carouselPages) { page in
                        chartView(for: page)
                            .frame(width: geo.size.width, height: max(geo.size.height, 1))
                            .id(page.period)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrollID)
            .modifier(ChartCarouselScrollSync(
                period: period,
                scrollID: $scrollID,
                lastPeriodChangeSource: $lastPeriodChangeSource,
                onCommitPeriod: onCommitPeriod
            ))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("charts.carousel.accessibilityLabel"))
        .accessibilityHint(Text("charts.carousel.accessibilityHint"))
    }

    /// One chart page inside the carousel. Centre receives the
    /// real `selectedItemID` binding; neighbours receive
    /// `.constant(nil)` so a tap on a peeking sector never
    /// commits a selection that belongs to a different period
    /// — the user would be staring at a "selected" Espresso
    /// segment for April while the header still reads May.
    @ViewBuilder
    private func chartView(for page: ChartsCarouselNeighbour) -> some View {
        let isCentre = page.period == period
        Group {
            if Self.hasChart(page.stats) {
                pageChart(for: page, isCentre: isCentre)
            } else {
                emptyChartPlaceholder
            }
        }
        // Soft dim on neighbours: "you're looking at the centre,
        // the side cards aren't active yet". Same 0.65 → 1.0
        // transition Apple Wallet's pass stack uses for
        // background passes.
        .opacity(page.period == visiblePeriod ? 1.0 : 0.65)
        .animation(.easeInOut(duration: 0.2), value: page.period == visiblePeriod)
    }

    @ViewBuilder
    private func pageChart(for page: ChartsCarouselNeighbour, isCentre: Bool) -> some View {
        switch chartType {
        case .donut:
            ChartsDonutChart(
                items: page.stats.items,
                selectedItemID: isCentre ? selectedItemID : nil,
                onSelectionChange: isCentre ? { selectedItemID = $0 } : { _ in },
                // v2.5: glyph follows the active grouping
                // axis. Each page's groupBy might differ in
                // theory but in practice they're all the
                // same (groupBy is global state). Use the
                // page's own value defensively.
                centerIconName: page.stats.groupBy.decorativeIconName
            )
            // C48 polish v1.2: fill the carousel page cell —
            // without this, Swift Charts keeps a modest default
            // plot size and the ring floats in empty space
            // (reads "too small" vs the card chrome).
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .bar:
            ChartsBarChart(
                items: page.stats.items,
                measure: page.stats.measure,
                baseCurrencyCode: page.stats.baseCurrencyCode,
                groupBy: page.stats.groupBy,
                resolver: resolver,
                selectedItemID: isCentre ? selectedItemID : nil,
                onSelectionChange: isCentre ? { selectedItemID = $0 } : { _ in },
                locale: locale
            )
        }
    }

    @ViewBuilder
    private var loadingPlaceholder: some View {
        switch chartType {
        case .donut:
            ChartsDonutSkeleton()
        case .bar:
            ChartsBarSkeleton()
        }
    }

    private var emptyChartPlaceholder: some View {
        VStack(spacing: AppSpacing.xs) {
            Image(systemName: chartType == .donut ? "chart.pie" : "chart.bar")
                .font(.system(size: 32))
                .foregroundStyle(Color.app.textTertiary)
            Text("charts.hero.empty")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Top-left block

    @ViewBuilder
    private var topLeftBlock: some View {
        if let item = selectedItem {
            selectedTopLeft(item: item)
        } else {
            totalTopLeft
        }
    }

    private var totalTopLeft: some View {
        let display = ChartsTotalDisplay.format(stats: stats, locale: locale)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                valueText(display)
                deltaTag
            }
            Group {
                if stats.measure == .spent && stats.hasConvertedAmounts {
                    Text("charts.hero.subtitle.spentAtCurrentRate")
                } else {
                    Text(stats.measure.heroSubtitleKey)
                }
            }
            .font(.app.footnote)
            .foregroundStyle(Color.app.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .combine)
    }

    private func selectedTopLeft(item: ChartsGroupItem) -> some View {
        let valueDisplay = ChartsTotalDisplay.formatValue(
            item.value,
            measure: stats.measure,
            currencyCode: stats.baseCurrencyCode,
            locale: locale
        )
        let title = displayTitle(for: item)
        let percent = Int(item.percent.rounded())
        return VStack(alignment: .leading, spacing: 2) {
            valueText(valueDisplay)
            Text("charts.donut.selected.subtitle \(title) \(percent)")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .combine)
    }

    /// Hero number with optional separated currency symbol.
    ///
    /// **D4 (polish v2.2):** for `.spent`, the currency symbol is
    /// pulled out of the formatted string and rendered as a
    /// tertiary suffix with an 8pt gap, so the digits stand alone
    /// visually (Apple Wallet / Stocks pattern). For `.cups`
    /// `unitSuffix` is `nil` already. For `.liters` we **drop**
    /// the unit suffix in the hero entirely (D7) — the measure
    /// subtitle ("Litres" / "Литров") right below carries the
    /// unit, and the bare number reads cleaner against the donut.
    @ViewBuilder
    private func valueText(_ display: ChartsTotalDisplay.Output) -> some View {
        let split = splitCurrency(from: display.value)
        // D1.2 (polish v2.4): drive `.numericText()` content
        // transition with a `Double` proxy of `stats.totalValue`
        // so SwiftUI ticks digits up/down on measure / period
        // changes (Apple Stocks ticker pattern). Cheap — only
        // re-renders the digit glyphs that actually change.
        let totalAsDouble = NSDecimalNumber(decimal: stats.totalValue).doubleValue
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            Text(split.numeric)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Color.app.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText(value: totalAsDouble))
                .animation(.smooth(duration: 0.4), value: totalAsDouble)
            if let symbol = split.currencySymbol {
                Text(symbol)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textTertiary)
            }
            // D7: liters' "L" / "Л" is omitted from the hero. Cups
            // already arrives with no suffix. The measure subtitle
            // below the value carries the unit semantics ("Litres"
            // / "Литров") — except below a litre, where the number is
            // in millilitres and needs its own unit (C110).
            if display.isMillilitres, let unit = display.unitSuffix {
                Text(unit)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textTertiary)
            }
        }
    }

    /// Pulls the currency symbol out of a formatted money string.
    /// Falls through to `(value, nil)` when the measure isn't
    /// `.spent` or the symbol can't be located — keeps the
    /// non-currency path identical to before.
    private func splitCurrency(from value: String) -> (numeric: String, currencySymbol: String?) {
        guard stats.measure == .spent else { return (value, nil) }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = stats.baseCurrencyCode
        guard let symbol = formatter.currencySymbol, !symbol.isEmpty,
              value.contains(symbol) else {
            return (value, nil)
        }
        let stripped = value
            .replacingOccurrences(of: symbol, with: "")
            // Trim NBSP (ru_RU separator) along with regular spaces
            // — both turn up as suffix glue between digits and the
            // symbol depending on locale.
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{00A0}"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stripped.isEmpty ? value : stripped, symbol)
    }

    // MARK: - Delta tag (absolute, soft)

    /// Soft tag carrying the absolute change vs the previous period:
    /// `↑ 10 200 ₽` and similar. Hidden when:
    ///
    /// - there's no previous period (`previousStats == nil`),
    /// - the change rounds to noise (`ChartsDelta.compute` returns
    ///   `nil` — same threshold the C45 percent path used),
    /// - or a sector is selected (per-sector vs prev-period would
    ///   need a different aggregation, out of scope here).
    ///
    /// **v2.3 redesign:** the inline "vs Apr" context is gone —
    /// `ChartsDeltaInfoSheet` now hosts the explanation behind a
    /// tap. The pill grew a 0.5pt `borderSubtle` stroke so it
    /// stays readable on dark theme (where `backgroundSecondary`
    /// reads close to the card surface) and a padding bump (`xs`
    /// vertical) for a more obviously tappable hit area.
    ///
    /// **C48 polish v1 — anim A + C + D:** numeric tick-up on the
    /// delta value (Stocks-style), smoothed colour crossfade on
    /// success/error flip (red ↔ green isn't an instant cut),
    /// and a `.symbolEffect(.bounce)` on the arrow when the
    /// direction changes. These fire on every `setPeriod` →
    /// recompute path, so a swipe-settle reads as a small
    /// "and the answer is …" beat instead of a silent number swap.
    @ViewBuilder
    private var deltaTag: some View {
        if let info = absoluteDeltaInfo, selectedItem == nil {
            // Snapshot the delta value as Double so SwiftUI's
            // `.contentTransition(.numericText(value:))` has a
            // monotonic key to interpolate through. Reading the
            // raw `Decimal` would force a parse on every diff.
            let deltaDouble = NSDecimalNumber(
                decimal: absoluteDeltaInfo?.absoluteValue ?? 0
            ).doubleValue
            let directionColor: Color = info.direction == .up
                ? Color.app.success.opacity(0.85)
                : Color.app.error.opacity(0.85)
            Button {
                isDeltaInfoSheetPresented = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: info.direction == .up ? "arrow.up.right" : "arrow.down.right")
                        .font(.app.caption2.weight(.semibold))
                        .foregroundStyle(directionColor)
                        .symbolEffect(.bounce, value: info.direction)
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(info.display.value)
                            .font(.app.caption1.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.app.textSecondary)
                            .contentTransition(.numericText(value: deltaDouble))
                            .animation(.smooth(duration: 0.4), value: deltaDouble)
                        if let suffix = info.display.unitSuffix {
                            Text(suffix)
                                .font(.app.caption2)
                                .foregroundStyle(Color.app.textTertiary)
                        }
                    }
                }
                .padding(.horizontal, AppSpacing.sm)
                .padding(.vertical, AppSpacing.xs)
                .background(AppShape.sm.fill(Color.app.backgroundSecondary))
                .overlay(AppShape.sm.stroke(Color.app.borderSubtle, lineWidth: 0.5))
                .contentShape(AppShape.sm)
                .animation(.smooth(duration: 0.4), value: info.direction)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                Text(info.direction == .up
                     ? "charts.delta.up.absolute.accessibility \(info.display.valueAccessibility)"
                     : "charts.delta.down.absolute.accessibility \(info.display.valueAccessibility)")
            )
            .accessibilityHint(Text("charts.delta.tag.hint"))
        }
    }

    private struct AbsoluteDeltaInfo {
        let display: ChartsTotalDisplay.Output
        let direction: ChartsDelta.Direction
        /// Raw decimal magnitude of the change. Carried alongside
        /// the formatted display string so the hero card can drive
        /// `.contentTransition(.numericText(value:))` with a stable
        /// `Double` proxy (anim A) without re-parsing the string.
        let absoluteValue: Decimal
    }

    private var absoluteDeltaInfo: AbsoluteDeltaInfo? {
        guard let delta = ChartsDelta.compute(
            current: stats.totalValue,
            previous: previousStats?.totalValue
        ),
        let prev = previousStats?.totalValue else { return nil }
        let absChange: Decimal = stats.totalValue >= prev
            ? stats.totalValue - prev
            : prev - stats.totalValue
        let display = ChartsTotalDisplay.formatValue(
            absChange,
            measure: stats.measure,
            currencyCode: stats.baseCurrencyCode,
            locale: locale
        )
        return AbsoluteDeltaInfo(
            display: display,
            direction: delta.direction,
            absoluteValue: absChange
        )
    }

    // MARK: - Top-right badge (records count)

    /// L4 (polish v2.2): badge swap from `[icon] N` → `"N записей"`
    /// (plural-aware text). Single token reads natively (Apple
    /// Calendar "12 events"), no glyph noise.
    ///
    /// **C48 polish v1 — anim B:** `.contentTransition(.numericText)`
    /// keyed on the count. After a swipe-settle the count tick-ups
    /// in place rather than blinking; same beat as the hero
    /// number above (Apple Calendar event-count, Mail unread
    /// badge).
    ///
    /// **C49:** the badge is now a tap target — opens `RecordsSheet`
    /// with the same period × filters × selected-sector slice the
    /// count represents. We wrap the pill in a `Button` only when
    /// `onTapRecordsBadge` is set, so SwiftUI previews / contexts
    /// without the sheet plumbing fall back to the static label
    /// (no dead tap targets).
    @ViewBuilder
    private var topRightBadge: some View {
        let count = selectedItem?.recordCount ?? stats.recordsInPeriod
        if count > 0 {
            if let onTapRecordsBadge {
                Button(action: onTapRecordsBadge) {
                    badgeLabel(count: count)
                        .contentShape(AppShape.pill)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("charts.records.badge \(count)"))
                .accessibilityHint(Text("charts.records.badge.hint"))
            } else {
                badgeLabel(count: count)
                    .accessibilityLabel(Text("charts.records.badge \(count)"))
            }
        }
    }

    /// Pure visual layer of the badge — wrapped or unwrapped by
    /// `topRightBadge` depending on whether a tap handler is wired.
    @ViewBuilder
    private func badgeLabel(count: Int) -> some View {
        Text("charts.records.badge \(count)")
            .font(.app.caption1.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Color.app.textSecondary)
            .contentTransition(.numericText(value: Double(count)))
            .animation(.smooth(duration: 0.4), value: count)
            // A long selected-item name on the left must truncate,
            // not squeeze the badge into a vertical strip.
            .fixedSize()
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, AppSpacing.xxs)
            .background(AppShape.pill.fill(Color.app.backgroundSecondary))
            .overlay(AppShape.pill.stroke(Color.app.borderSubtle, lineWidth: 0.5))
    }

    // MARK: - Helpers

    /// Resolves an item to its display title using the filter
    /// resolver. Items without a filter value (the synthetic
    /// "Unknown" bucket) show a localised "Other" label.
    private func displayTitle(for item: ChartsGroupItem) -> String {
        guard let filterValue = item.filterValue else {
            return String(localized: "charts.donut.selected.unknown")
        }
        let kind: ChartsFilter.Kind
        switch stats.groupBy {
        case .drinkType: kind = .drinkType
        case .country: kind = .country
        case .city: kind = .city
        }
        let filter = ChartsFilter(kind: kind, value: filterValue)
        return resolver.display(filter).title
    }

}

// MARK: - ChartsMeasure UI metadata

extension ChartsMeasure {
    /// Subtitle shown under the big number ("Spent", "Cups",
    /// "Litres"). Localised; the period chip carries the actual
    /// time-frame label.
    var heroSubtitleKey: LocalizedStringKey {
        switch self {
        case .spent:  return "charts.hero.subtitle.spent"
        case .cups:   return "charts.hero.subtitle.cups"
        case .liters: return "charts.hero.subtitle.liters"
        }
    }
}

// MARK: - Carousel support types (C48 polish v1)

/// What triggered the most recent `ChartsViewModel.period` change.
/// `ChartsView`'s content cross-fade reads this on `period`-change
/// to decide whether to fire (period sheet, programmatic resets)
/// or stay quiet (carousel swipe — the swipe is the motion cue
/// already, stacking a fade reads as a smudged second animation).
public enum ChartsPeriodChangeSource: Equatable, Sendable {
    /// Period sheet apply, programmatic reset, future chevrons.
    case external
    /// Carousel swipe-settle.
    case swipe
}

/// One neighbouring page in the chart-only carousel inside
/// `ChartsHeroCard`. Carries just the period and its computed
/// `ChartsStats` — neighbours never render their own header /
/// delta tag (those live in the static heroCard frame), so we
/// don't thread `previousStats` for them.
public struct ChartsCarouselNeighbour: Equatable, Identifiable, Sendable {
    public let period: ChartsPeriod
    public let stats: ChartsStats
    public var id: ChartsPeriod { period }

    public init(period: ChartsPeriod, stats: ChartsStats) {
        self.period = period
        self.stats = stats
    }
}

/// Bidirectional `scrollPosition` ↔ `period` glue, factored out as
/// a `ViewModifier` so both donut and bar carousels share the same
/// commit/recentre logic. The view caller wires two states
/// (`scrollID`, `lastPeriodChangeSource`)
/// and an `onCommitPeriod` closure; everything else lives here.
private struct ChartCarouselScrollSync: ViewModifier {

    let period: ChartsPeriod
    @Binding var scrollID: ChartsPeriod?
    @Binding var lastPeriodChangeSource: ChartsPeriodChangeSource
    let onCommitPeriod: (ChartsPeriod) -> Void

    @State private var scrollPhase: ScrollPhase = .idle

    func body(content: Content) -> some View {
        content
            .onAppear {
                // Seed scrollID without firing `lastPeriodChangeSource
                // = .swipe` (nothing was swiped). Re-seeded on every
                // appearance, not just the first: while an empty
                // period shows the placeholder the carousel is out of
                // the hierarchy and misses period changes, and coming
                // back with a stale scrollID scrolled it to a
                // neighbour page, leaving the chart blank (C110).
                scrollID = period
            }
            .onChange(of: period) { _, newPeriod in
                // VM-driven period change (period sheet apply,
                // future chevron, programmatic reset). Re-centre
                // **without animation** so the scroll position
                // doesn't visually slide while the underlying
                // stats also redraw — that double motion looks
                // smudged. `Transaction(animation: nil)` is the
                // SwiftUI canon for "apply this state mutation
                // without inheriting the ambient animation".
                withTransaction(Transaction(animation: nil)) {
                    scrollID = newPeriod
                }
            }
            // `scrollID` flips mid-deceleration, as soon as the next
            // page becomes the most visible one. Committing there
            // rebuilt the page list under a still-moving scroll: the
            // content shifted by a page, a stray neighbour flashed by
            // and the settle could land one period further than swiped.
            // Commit only once the scroll is at rest. The phase can go
            // idle a moment before `scrollID` catches up, so whichever
            // of the two arrives last commits.
            .onScrollPhaseChange { _, newPhase in
                scrollPhase = newPhase
                if newPhase == .idle { commitIfNeeded() }
            }
            .onChange(of: scrollID) { _, _ in
                if scrollPhase == .idle { commitIfNeeded() }
            }
    }

    private func commitIfNeeded() {
        guard let newID = scrollID, newID != period else { return }
        lastPeriodChangeSource = .swipe
        playCarouselSettleHaptic()
        onCommitPeriod(newID)
    }

    /// **C48 polish v1 — anim E.** Light haptic on settle. Same
    /// `.light` intensity used on donut sector tap (C46 polish
    /// v2.4) — the "small commit" feedback vocabulary stays
    /// consistent. Wrapped in `#if canImport(UIKit)` for Mac
    /// Catalyst safety; production iOS always has it.
    private func playCarouselSettleHaptic() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}

/// Compact dot strip under the carousel. One dot per available carousel page,
/// the active one solid `brandPrimary`, the rest muted
/// `textTertiary` at low opacity.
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
    }
}

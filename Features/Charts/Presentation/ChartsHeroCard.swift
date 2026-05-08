import SwiftUI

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
/// (period is now the first, non-removable chip), so the
/// `canGoPrev` / `canGoNext` edge-peek strips that hinted at the
/// adjacent chevron arrows are gone too. Period stepping happens
/// either through the period sheet today or — once C48 lands —
/// through the carousel's swipe gesture.
struct ChartsHeroCard: View {

    let stats: ChartsStats
    let previousStats: ChartsStats?
    let period: ChartsPeriod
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

    /// **v2.3:** local presentation flag for the delta-explainer
    /// sheet. Tap on the soft delta tag flips it `true`.
    @State private var isDeltaInfoSheetPresented: Bool = false

    init(
        stats: ChartsStats,
        previousStats: ChartsStats?,
        period: ChartsPeriod,
        chartType: ChartsChartType,
        resolver: ChartsFilterDisplayResolver,
        isLoading: Bool,
        selectedItemID: Binding<String?>,
        locale: Locale = .current
    ) {
        self.stats = stats
        self.previousStats = previousStats
        self.period = period
        self.chartType = chartType
        self.resolver = resolver
        self.isLoading = isLoading
        self._selectedItemID = selectedItemID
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

    /// Renders the concrete chart iff there are items to draw and a
    /// non-zero total. Same predicate for donut and bar — both rely
    /// on positive values to produce a meaningful visualisation.
    /// Otherwise we render a quiet "no data" placeholder.
    private var hasChart: Bool {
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

    /// **C47 polish v1:** chart region branches structurally on
    /// `chartType` so SwiftUI's diff sees a real insert/remove and
    /// fires the `.transition(.opacity)` cross-fade. The first
    /// pass relied on `.id()` to force a remount inside a
    /// non-changing if-branch — that triggered a teardown but the
    /// transition never animated because the structural shape
    /// stayed the same.
    ///
    /// The order of branches matters:
    ///
    /// 1. `isLoading` wins — skeleton over everything else,
    ///    independent of chartType.
    /// 2. `!hasChart` — empty placeholder when there's nothing to
    ///    draw, also independent of chartType (icon picks itself
    ///    based on chartType for cohesion).
    /// 3. The remaining two branches are the real chartType flip,
    ///    each rendered as its own `if` so SwiftUI sees them as
    ///    siblings during the diff.
    @ViewBuilder
    private var chartRegion: some View {
        ZStack {
            if isLoading {
                loadingPlaceholder
                    .transition(.opacity)
            } else if !hasChart {
                emptyChartPlaceholder
                    .transition(.opacity)
            } else if chartType == .donut {
                ChartsDonutChart(
                    items: stats.items,
                    selectedItemID: selectedItemID,
                    onSelectionChange: { selectedItemID = $0 },
                    // v2.5: glyph follows the active grouping axis.
                    // Sourced from `stats.groupBy` so the donut
                    // centre reflects the same dimension that
                    // built the items — never out of sync with
                    // the list under it.
                    centerIconName: stats.groupBy.decorativeIconName
                )
                .transition(.opacity)
            } else {
                ChartsBarChart(
                    items: stats.items,
                    measure: stats.measure,
                    baseCurrencyCode: stats.baseCurrencyCode,
                    groupBy: stats.groupBy,
                    resolver: resolver,
                    selectedItemID: selectedItemID,
                    onSelectionChange: { selectedItemID = $0 },
                    locale: locale
                )
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: chartType)
        .animation(.easeInOut(duration: 0.25), value: isLoading)
        .animation(.easeInOut(duration: 0.25), value: hasChart)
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
                valueText(value: display.value)
                deltaTag
            }
            Text(stats.measure.heroSubtitleKey)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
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
            valueText(value: valueDisplay.value)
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
    private func valueText(value: String) -> some View {
        let split = splitCurrency(from: value)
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
            // / "Литров"), so we never render a unit token next to
            // the bare number here.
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
    @ViewBuilder
    private var deltaTag: some View {
        if let info = absoluteDeltaInfo, selectedItem == nil {
            Button {
                isDeltaInfoSheetPresented = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: info.direction == .up ? "arrow.up.right" : "arrow.down.right")
                        .font(.app.caption2.weight(.semibold))
                        .foregroundStyle(info.direction == .up
                                         ? Color.app.success.opacity(0.85)
                                         : Color.app.error.opacity(0.85))
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(info.display.value)
                            .font(.app.caption1.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.app.textSecondary)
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
        return AbsoluteDeltaInfo(display: display, direction: delta.direction)
    }

    // MARK: - Top-right badge (records count)

    /// L4 (polish v2.2): badge swap from `[icon] N` → `"N записей"`
    /// (plural-aware text). Single token reads natively (Apple
    /// Calendar "12 events"), no glyph noise. Tap-to-open is wired
    /// in C49 via `RecordsSheet`; for now the badge is a
    /// non-interactive label.
    @ViewBuilder
    private var topRightBadge: some View {
        let count = selectedItem?.recordCount ?? stats.recordsInPeriod
        if count > 0 {
            Text("charts.records.badge \(count)")
                .font(.app.caption1.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textSecondary)
                .padding(.horizontal, AppSpacing.sm)
                .padding(.vertical, AppSpacing.xxs)
                .background(AppShape.pill.fill(Color.app.backgroundSecondary))
                .overlay(AppShape.pill.stroke(Color.app.borderSubtle, lineWidth: 0.5))
                .accessibilityLabel(Text("charts.records.badge \(count)"))
        }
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

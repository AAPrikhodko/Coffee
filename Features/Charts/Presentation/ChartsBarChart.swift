import SwiftUI
import Charts
#if canImport(UIKit)
import UIKit
#endif

/// Horizontal-bar visualisation for the Charts hero (C47).
///
/// Mirrors `ChartsDonutChart` in everything that matters for
/// consistency: same data shape (`[ChartsGroupItem]`), same palette
/// (`ChartsItemPalette` indexed by sorted position), same selection
/// model (`String?` id Binding hoisted to the parent so the list
/// row in `ChartsItemListSection` can highlight in lock-step).
///
/// Why horizontal bars
/// ------------------
///
/// Our items are categorical (drink type / country / city), not
/// time-series. Vertical columns would force long category labels
/// under bars (truncated or rotated, both ugly). Horizontal bars
/// put the labels on the left at full width, with the value
/// annotation on the right — same shape Apple Health uses in
/// "Sources" and "Categories" detail screens.
///
/// Animation parity with v2.4
/// --------------------------
///
/// Donut already morphs sector angles when items change between
/// snapshots and ticks the hero number with `numericText`. The bar
/// chart re-uses both ideas:
///
/// - `.animation(.smooth(0.45), value: items)` lets Swift Charts
///   re-tween bar lengths between data updates (period change /
///   measure switch / drill).
/// - End-of-bar annotation `Text` carries
///   `.contentTransition(.numericText(value:))` so digits roll up
///   in lock-step with the bar that produced them.
///
/// First-load sweep from zero is **not** done here — same reason
/// the donut doesn't sweep on every period change: a per-mount
/// "growth from 0" reads as a loader, not polish, by the second
/// repetition. We can add it later as a separate v-step if manual
/// smoke says cold-launch deserves it.
struct ChartsBarChart: View {

    let items: [ChartsGroupItem]
    let measure: ChartsMeasure
    let baseCurrencyCode: String
    let groupBy: ChartsGroupBy
    let resolver: ChartsFilterDisplayResolver
    let selectedItemID: String?
    let onSelectionChange: (String?) -> Void
    let locale: Locale

    /// Cached title strings, in the same order as `items`. Built
    /// once at body evaluation so `Chart` and the tap-resolver
    /// agree on which row index maps to which item id — String
    /// match on display title is fragile across Unknown buckets
    /// and locale changes, so we keep the lookup explicit.
    private var resolvedRows: [(id: String, title: String, value: Decimal)] {
        let titles = Self.uniqueTitles(items.map(displayTitle(for:)))
        return zip(items, titles).map { item, title in
            (id: item.id, title: title, value: item.value)
        }
    }

    /// The y-axis is keyed by title, so equal titles would merge into
    /// one bar (two deleted custom drinks both read "Unknown drink").
    /// Repeats get " 2", " 3", … in order of appearance.
    static func uniqueTitles(_ titles: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return titles.map { title in
            let count = (seen[title] ?? 0) + 1
            seen[title] = count
            return count == 1 ? title : "\(title) \(count)"
        }
    }

    var body: some View {
        Chart(resolvedRows, id: \.id) { row in
            barMark(for: row)
        }
        .chartLegend(.hidden)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic) { _ in
                AxisValueLabel()
                    .font(.app.caption2)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        handleTap(at: location, proxy: proxy, geo: geo)
                    }
            }
        }
        .animation(.snappy(duration: 0.25), value: selectedItemID)
        // Items' identity composition — order or membership change
        // (period, measure, drill).
        .animation(.smooth(duration: 0.45), value: items.map(\.id))
        // Same items, different magnitudes — just re-interpolate
        // bar lengths without touching identities. Numeric proxy
        // because `Decimal` is Equatable but not Animatable for the
        // value-driven `.animation(value:)` modifier.
        .animation(
            .smooth(duration: 0.45),
            value: items.map { NSDecimalNumber(decimal: $0.value).doubleValue }
        )
        .accessibilityLabel("charts.bar.accessibilityLabel")
    }

    @ChartContentBuilder
    private func barMark(for row: (id: String, title: String, value: Decimal)) -> some ChartContent {
        let isSelected = selectedItemID == row.id
        let isOtherSelected = selectedItemID != nil && !isSelected
        let index = items.firstIndex(where: { $0.id == row.id }) ?? 0
        let valueAsDouble = NSDecimalNumber(decimal: row.value).doubleValue
        let display = ChartsTotalDisplay.formatValue(
            row.value,
            measure: measure,
            currencyCode: baseCurrencyCode,
            locale: locale
        )

        BarMark(
            x: .value("Value", row.value),
            y: .value("Group", row.title)
        )
        .cornerRadius(4)
        .foregroundStyle(ChartsItemPalette.color(forIndex: index))
        .opacity(isOtherSelected ? 0.4 : 1.0)
        .annotation(position: .trailing, alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(display.value)
                    .font(.app.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textSecondary)
                    .contentTransition(.numericText(value: valueAsDouble))
                    .animation(.smooth(duration: 0.45), value: valueAsDouble)
                if let suffix = display.unitSuffix {
                    Text(suffix)
                        .font(.app.caption2)
                        .foregroundStyle(Color.app.textTertiary)
                }
            }
            .opacity(isOtherSelected ? 0.4 : 1.0)
        }
    }

    // MARK: - Tap handling

    /// Resolves a tap to either a bar id or `nil` (deselect).
    /// Uses `proxy.value(atY:)` to read the categorical y value at
    /// the tap point. Matching back to `items` happens through the
    /// display title — that's the only string Swift Charts knows
    /// for the y-axis. Collisions on title are exceedingly rare
    /// because user-visible drink names / country labels are
    /// distinct in any single grouping; we accept the limitation
    /// for v1.
    private func handleTap(at location: CGPoint, proxy: ChartProxy, geo: GeometryProxy) {
        guard let anchor = proxy.plotFrame else { return }
        let plotFrame = geo[anchor]
        guard plotFrame.contains(location) else {
            // Outside the plot area — same semantics as donut: a
            // tap in empty space deselects.
            if selectedItemID != nil {
                onSelectionChange(nil)
            }
            return
        }

        let yInPlot = location.y - plotFrame.minY
        guard let title: String = proxy.value(atY: yInPlot, as: String.self),
              let row = resolvedRows.first(where: { $0.title == title }) else {
            return
        }

        playSelectionHaptic()

        if row.id == selectedItemID {
            onSelectionChange(nil)
        } else {
            onSelectionChange(row.id)
        }
    }

    private func playSelectionHaptic() {
        #if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }

    // MARK: - Display title resolution

    /// Maps an item back to its presentation title via the resolver.
    /// Mirrors `ChartsItemListSection.displayTitle(for:)` — the
    /// list and the bar chart speak the same names so the user
    /// can scan from one to the other without re-parsing.
    private func displayTitle(for item: ChartsGroupItem) -> String {
        guard let filterValue = item.filterValue else {
            return String(localized: "charts.donut.selected.unknown")
        }
        let kind: ChartsFilter.Kind
        switch groupBy {
        case .drinkType: kind = .drinkType
        case .country:   kind = .country
        case .city:      kind = .city
        }
        let filter = ChartsFilter(kind: kind, value: filterValue)
        return resolver.display(filter).title
    }
}

import SwiftUI
import Charts

/// Donut visualisation for the Charts hero (C45).
///
/// One `SectorMark` per `ChartsGroupItem`, sized by `value`. Sectors
/// share the same colour palette as the list rows under the chart
/// (`ChartsItemPalette`), so the visual grouping stays consistent
/// between the donut and the C47 drill-down list.
///
/// Selection
/// ---------
///
/// The donut owns the `chartAngleSelection` binding internally and
/// translates the cumulative-angle hit into the item's stable
/// `id` via `onSelectionChange`. The parent decides what to do
/// with that — `ChartsHeroCard` swaps the centred hero text from
/// "Total" to the per-sector name + value.
///
/// While a sector is selected:
/// - it grows outward (`.ratio(1.0)` instead of `.ratio(0.85)`),
/// - other sectors fade to 40 % opacity so the eye locks onto the
///   active group,
/// - the change animates with a short snappy spring so the bump
///   feels tactile.
///
/// Tap-outside (anywhere outside any sector) returns a `nil`
/// selection.
struct ChartsDonutChart: View {

    let items: [ChartsGroupItem]
    let selectedItemID: String?
    let onSelectionChange: (String?) -> Void

    /// Selection raw angle bound to `chartAngleSelection`. We
    /// translate it to `String?` (the `id` of the hit item) before
    /// surfacing to the parent.
    @State private var selectedAngle: Decimal?

    var body: some View {
        Chart(Array(items.enumerated()), id: \.element.id) { index, item in
            sectorMark(for: item, at: index)
        }
        .chartAngleSelection(value: $selectedAngle)
        .chartLegend(.hidden)
        .onChange(of: selectedAngle) { _, newAngle in
            onSelectionChange(resolveItemID(at: newAngle))
        }
        .animation(.snappy(duration: 0.25), value: selectedItemID)
        .accessibilityLabel("charts.donut.accessibilityLabel")
    }

    @ChartContentBuilder
    private func sectorMark(for item: ChartsGroupItem, at index: Int) -> some ChartContent {
        let isSelected = selectedItemID == item.id
        let isOtherSelected = selectedItemID != nil && !isSelected

        SectorMark(
            angle: .value("Value", item.value),
            innerRadius: .ratio(0.6),
            outerRadius: .ratio(isSelected ? 1.0 : 0.85),
            angularInset: 1
        )
        .cornerRadius(4)
        .foregroundStyle(ChartsItemPalette.color(forIndex: index))
        .opacity(isOtherSelected ? 0.4 : 1.0)
    }

    /// Walks `items` accumulating their `value` and returns the id
    /// of whichever item contains `angle`. Returns `nil` when the
    /// angle is `nil` (tap-outside) or the items list is empty.
    private func resolveItemID(at angle: Decimal?) -> String? {
        guard let angle else { return nil }
        var cumulative: Decimal = 0
        for item in items {
            cumulative += item.value
            if angle <= cumulative {
                return item.id
            }
        }
        // Defensive: `angle` exceeded total — shouldn't happen with
        // `chartAngleSelection`, but if it does, fall back to last.
        return items.last?.id
    }
}

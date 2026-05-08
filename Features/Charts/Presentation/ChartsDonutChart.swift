import SwiftUI
import Charts
#if canImport(UIKit)
import UIKit
#endif

/// Donut visualisation for the Charts hero (C45 + v5 polish).
///
/// One `SectorMark` per `ChartsGroupItem`, sized by `value`. Sectors
/// share the same colour palette as the list rows under the chart
/// (`ChartsItemPalette`), so the visual grouping stays consistent
/// between the donut and the C46 drill-down list.
///
/// Tap-to-toggle selection (v5 fix)
/// --------------------------------
///
/// The first cut of C45 used `chartAngleSelection(value: $selectedAngle)`
/// — Apple's built-in selection API on `Chart`. That API is
/// **drag-driven**: `value` updates while a finger is down and resets
/// to `nil` on release. Manual smoke caught the regression: a plain
/// tap looked like "select then immediately deselect" because the
/// gesture lifecycle ended before the user saw the swap.
///
/// v5 replaces it with an explicit tap gesture sitting on top of the
/// chart via `chartOverlay`. We:
///
/// 1. Capture the tap location in plot-area coordinates.
/// 2. Compute the polar angle (clockwise from 12 o'clock) and the
///    radius from the centre.
/// 3. Reject taps outside the ring (with a small ±slack for thumb
///    forgiveness) — those become a deselect.
/// 4. Convert the angle to a fraction of `2π`, multiply by the
///    items' total value, and walk the cumulative sums to find
///    which sector that fraction falls inside.
/// 5. Toggle: tapping the already-selected sector clears, tapping a
///    different sector swaps, tapping outside the ring clears.
///
/// While a sector is selected:
/// - it grows outward (`.ratio(1.0)` instead of `.ratio(0.85)`),
/// - other sectors fade to 40 % opacity so the eye locks onto the
///   active group,
/// - the change animates with a short snappy spring so the bump
///   feels tactile.
struct ChartsDonutChart: View {

    let items: [ChartsGroupItem]
    let selectedItemID: String?
    let onSelectionChange: (String?) -> Void

    /// SF Symbol drawn faintly inside the donut hole when no sector
    /// is selected. `nil` skips the decoration entirely. Owned by
    /// the parent so the icon can switch with `groupBy`
    /// (cup → globe → building.2). Kept as a plain `String` —
    /// `ChartsDonutChart` deliberately stays a presentation
    /// primitive that knows about Swift Charts, not domain enums.
    let centerIconName: String?

    /// Slack around the ring edges, in points. Forgives thumb
    /// landings a few pixels off the visible ring.
    private static let hitSlack: CGFloat = 8

    private var totalValue: Double {
        items.reduce(0.0) { acc, item in
            acc + NSDecimalNumber(decimal: item.value).doubleValue
        }
    }

    var body: some View {
        Chart(Array(items.enumerated()), id: \.element.id) { index, item in
            sectorMark(for: item, at: index)
        }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geo in
                ZStack {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            handleTap(at: location, proxy: proxy, geo: geo)
                        }
                    centerDecoration(proxy: proxy, geo: geo)
                }
            }
        }
        .animation(.snappy(duration: 0.25), value: selectedItemID)
        // D1 (polish v2.4): smooth interpolation when items change
        // between snapshots — Swift Charts re-tweens the
        // `SectorMark` angle/radius pairs, which reads as a
        // sweeping morph rather than an abrupt re-layout when the
        // user changes period or measure.
        .animation(.smooth(duration: 0.45), value: items.map(\.id))
        .animation(.smooth(duration: 0.45), value: items.map { NSDecimalNumber(decimal: $0.value).doubleValue })
        .accessibilityLabel("charts.donut.accessibilityLabel")
    }

    /// **D12-4 (polish v2.4):** decorative glyph parked inside the
    /// donut hole when nothing is selected. Keeps the centre from
    /// feeling empty without competing with the numbers in the
    /// hero header. Apple Activity rings use a similar trick — a
    /// faint silhouette sits behind the rings when no workout is
    /// highlighted.
    ///
    /// **v2.5:** the icon now follows the active grouping axis
    /// (cup → globe → building.2) via `centerIconName`. Donut and
    /// the GroupBy counter at the top of the list together speak
    /// the same dimension at a glance.
    @ViewBuilder
    private func centerDecoration(proxy: ChartProxy, geo: GeometryProxy) -> some View {
        if selectedItemID == nil, !items.isEmpty,
           let iconName = centerIconName,
           let anchor = proxy.plotFrame {
            let frame = geo[anchor]
            Image(systemName: iconName)
                .font(.system(size: min(frame.width, frame.height) * 0.18))
                .foregroundStyle(Color.app.textTertiary.opacity(0.18))
                .position(x: frame.midX, y: frame.midY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
                // v2.5: cross-fade between glyphs when the user
                // switches groupBy without unmounting the chart.
                .id(iconName)
        }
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

    // MARK: - Tap handling

    /// Resolves a tap location to either a sector id or `nil`
    /// (deselect). Centralised so the geometry math stays out of the
    /// view body and is easier to reason about.
    private func handleTap(at location: CGPoint, proxy: ChartProxy, geo: GeometryProxy) {
        // `plotFrame` replaces the deprecated `plotAreaFrame` in
        // iOS 17. Anchor unwrap is defensive — the chart is laid
        // out by the time a tap arrives.
        guard let anchor = proxy.plotFrame else { return }
        let frame = geo[anchor]
        let cx = frame.midX
        let cy = frame.midY
        let dx = location.x - cx
        let dy = location.y - cy
        let radius = sqrt(dx * dx + dy * dy)

        // Outer matches the bumped selected radius (.ratio(1.0)) +
        // slack — so a thumb on the very edge of a non-selected
        // sector (which only draws to 0.85) still hits.
        let halfMin = min(frame.width, frame.height) / 2
        let innerR = halfMin * 0.6
        let outerR = halfMin * 1.0

        guard radius >= innerR - Self.hitSlack,
              radius <= outerR + Self.hitSlack else {
            // Outside the ring (donut hole or beyond outer rim).
            if selectedItemID != nil {
                onSelectionChange(nil)
            }
            return
        }

        // SectorMark lays out with the first sector starting at
        // 12 o'clock and proceeds clockwise. Convert (dx, dy) into
        // a "clockwise from top" angle: `atan2(dx, -dy)`. The y
        // axis is flipped in screen coords so we negate dy.
        var angle = atan2(Double(dx), Double(-dy))
        if angle < 0 { angle += 2 * .pi }
        let fraction = angle / (2 * .pi)

        let total = totalValue
        guard total > 0 else { return }
        let cumulativeTarget = total * fraction
        let resolvedID = itemID(atCumulativeValue: cumulativeTarget)

        // D12-1 (polish v2.4): light haptic on every successful
        // sector resolution — same family as Apple Maps pins and
        // Health day-cell taps. Matched to `.snappy(0.25)`
        // animation so finger feedback and visual flicker land
        // on the same beat.
        playSelectionHaptic()

        if let resolvedID, resolvedID == selectedItemID {
            // Same-sector tap → toggle off.
            onSelectionChange(nil)
        } else {
            onSelectionChange(resolvedID)
        }
    }

    private func playSelectionHaptic() {
        #if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }

    /// Walks `items` summing their `value` until we reach
    /// `cumulativeValue`. Returns the id of whichever item contains
    /// that point, or the last item as a defensive fallback (the
    /// fraction calculation can land *exactly* on the boundary
    /// after rounding).
    private func itemID(atCumulativeValue cumulativeValue: Double) -> String? {
        guard !items.isEmpty else { return nil }
        var cumulative: Double = 0
        for item in items {
            cumulative += NSDecimalNumber(decimal: item.value).doubleValue
            if cumulativeValue <= cumulative {
                return item.id
            }
        }
        return items.last?.id
    }
}

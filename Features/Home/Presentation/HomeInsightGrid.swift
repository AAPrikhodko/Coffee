import SwiftUI

/// 2-column grid of compact insight tiles (C70, span-2 rule added
/// in C71).
///
/// Lays out N tiles in two columns. The hero insight
/// (`insights.first`) and the `latestSip` insight are rendered
/// separately by `HomeInsightHero` and `HomeLatestSipFooter` — this
/// grid takes the middle: every other priority-ranked insight.
///
/// Layout decisions
/// ----------------
///
/// - Two equal columns at all device widths. Three columns on Plus /
///   Max would shrink each tile below the "name + value + caption"
///   minimum width.
/// - **Span-2 rule for odd count** (C71). When the grid receives an
///   odd number of tiles, the very last tile fills the full row
///   instead of leaving an awkward empty cell to its right. This
///   keeps the bottom edge of the grid flat and avoids the "did
///   something fail to load?" feeling of a half-empty row.
/// - Rows are laid out explicitly as `HStack`-of-pairs rather than
///   `LazyVGrid` because `LazyVGrid` cannot natively span a cell
///   without writing a `Layout`. The pair layout costs ~10 LoC,
///   matches LazyVGrid visually, and gives us the span behaviour
///   for free.
///
/// Empty payload behaviour
/// -----------------------
///
/// Returns `EmptyView` when there is nothing to render — `HomeView`
/// uses this directly without an outer `if !insights.isEmpty`
/// guard to keep the call-site free of branching.
public struct HomeInsightGrid: View {

    public let tiles: [HomeInsight]
    public let drinkTypeName: (String) -> String?
    public let placeTypeName: (String) -> String?
    public let onTap: (HomeInsight) -> Void

    public init(
        tiles: [HomeInsight],
        drinkTypeName: @escaping (String) -> String?,
        placeTypeName: @escaping (String) -> String?,
        onTap: @escaping (HomeInsight) -> Void
    ) {
        self.tiles = tiles
        self.drinkTypeName = drinkTypeName
        self.placeTypeName = placeTypeName
        self.onTap = onTap
    }

    public var body: some View {
        if tiles.isEmpty {
            EmptyView()
        } else {
            VStack(spacing: AppSpacing.md) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    rowView(row)
                }
            }
        }
    }

    // MARK: - Layout

    /// Splits the tiles into rows of (up to) two. The trailing
    /// single-tile row triggers the span-2 layout in `rowView`.
    private var rows: [[HomeInsight]] {
        guard !tiles.isEmpty else { return [] }
        var result: [[HomeInsight]] = []
        var index = 0
        while index < tiles.count {
            let end = min(index + 2, tiles.count)
            result.append(Array(tiles[index..<end]))
            index = end
        }
        return result
    }

    @ViewBuilder
    private func rowView(_ row: [HomeInsight]) -> some View {
        if row.count == 2 {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                tileView(row[0])
                    .frame(maxWidth: .infinity)
                tileView(row[1])
                    .frame(maxWidth: .infinity)
            }
        } else if let only = row.first {
            // Span-2 rule: the orphan tile gets the full row width
            // instead of leaving an empty cell. The grid still feels
            // grid-y because the tile keeps its tile chrome —
            // `HomeInsightTile` doesn't grow vertically when given
            // more width, just expands horizontally.
            tileView(only, layout: .wide)
        }
    }

    @ViewBuilder
    private func tileView(
        _ insight: HomeInsight,
        layout: HomeInsightTile.Layout = .compact
    ) -> some View {
        HomeInsightTile(
            content: HomeInsightContentBuilder.tile(
                for: insight,
                drinkTypeName: drinkTypeName,
                placeTypeName: placeTypeName
            ),
            layout: layout,
            onTap: { onTap(insight) }
        )
    }
}

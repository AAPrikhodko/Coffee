import SwiftUI

/// 2-column grid of compact insight tiles (C70).
///
/// Lays out up to N tiles in two columns via `LazyVGrid`. The hero
/// insight (`insights.first`) is rendered separately by `HomeInsightHero`
/// — this grid takes the tail (`insights.dropFirst()`).
///
/// Layout decisions
/// ----------------
///
/// - Two columns (`GridItem(.flexible(), spacing: AppSpacing.md)` × 2)
///   so each tile gets ~half the screen at all device widths. Three
///   columns on Plus / Max devices would shrink each tile below the
///   "name + value + caption" minimum width.
/// - No explicit row-spacing overrides: `LazyVGrid` aligns rows by
///   the tallest tile in each row, which keeps the visual rhythm
///   intact even when one tile carries a longer translated string.
/// - No artificial cap on tile count — the evaluator emits at most
///   7 (8 kinds − hero) so 4 rows is the natural upper bound. If a
///   future iteration adds a 9th kind that flows into the grid it
///   will just add half a row without any code change here.
///
/// Empty payload behaviour
/// -----------------------
///
/// Returns `EmptyView` when there is nothing to render — `HomeView`
/// uses this directly without an outer `if !insights.isEmpty` guard
/// to keep the call-site free of branching.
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

    private static let columns: [GridItem] = [
        GridItem(.flexible(), spacing: AppSpacing.md),
        GridItem(.flexible(), spacing: AppSpacing.md)
    ]

    public var body: some View {
        if tiles.isEmpty {
            EmptyView()
        } else {
            LazyVGrid(columns: Self.columns, spacing: AppSpacing.md) {
                ForEach(tiles) { insight in
                    HomeInsightTile(
                        content: HomeInsightContentBuilder.tile(
                            for: insight,
                            drinkTypeName: drinkTypeName,
                            placeTypeName: placeTypeName
                        ),
                        onTap: { onTap(insight) }
                    )
                }
            }
        }
    }
}

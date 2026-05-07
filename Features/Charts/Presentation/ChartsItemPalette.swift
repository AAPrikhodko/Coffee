import SwiftUI

/// Color palette for donut / bar / list-row visuals in Charts (C45+).
///
/// Eight brand-tinted colors sourced from `AppPalette.DrinkAccent` —
/// these were tuned in Phase 0 to be visually cohesive while staying
/// distinguishable side-by-side, which is exactly what donut sectors
/// need. Items at indices 8+ collapse to a neutral `tailColor` so
/// the long tail stays visible without exhausting the memorable
/// head colors or repeating them in a way that suggests two
/// different items are the same group.
///
/// Why ordered, not hashed
/// -----------------------
///
/// `ChartsStats` already sorts items by value descending, so the
/// largest sector always lands at index 0 and gets the strongest
/// "anchor" color. Hashing by id would scatter colors based on the
/// underlying drinkType / country / city string — the user would
/// see the dominant sector painted in a random tone, breaking the
/// visual hierarchy.
public enum ChartsItemPalette {

    /// The eight head colors. Picked to alternate dark / light /
    /// medium so adjacent donut sectors don't blur into each other.
    private static let palette: [Color] = [
        AppPalette.DrinkAccent.espresso,    // darkest brown
        AppPalette.DrinkAccent.cappuccino,  // light cream
        AppPalette.DrinkAccent.mocha,       // chocolate
        AppPalette.DrinkAccent.latte,       // pale cream
        AppPalette.DrinkAccent.americano,   // medium brown
        AppPalette.DrinkAccent.flatWhite,   // very light
        AppPalette.DrinkAccent.macchiato,   // medium-light
        AppPalette.DrinkAccent.cortado,     // medium
    ]

    /// Color used for items 8 and beyond. Neutral so the tail reads
    /// as "everything else" without competing with head colors.
    public static let tailColor: Color = AppPalette.textTertiary

    /// Number of distinct head colors before the tail kicks in.
    public static var headCount: Int { palette.count }

    /// Maps an item's position in the (value-descending) item list
    /// to a stable color. Out-of-range or negative indices fall back
    /// to `tailColor` defensively.
    public static func color(forIndex index: Int) -> Color {
        guard index >= 0, index < palette.count else { return tailColor }
        return palette[index]
    }
}

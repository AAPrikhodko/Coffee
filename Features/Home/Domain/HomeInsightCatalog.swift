import Foundation

/// Presentation + behaviour metadata for one insight kind — the
/// things UI needs to render a tile / detail sheet that aren't
/// carried inside the `HomeInsight` payload itself.
///
/// Mirrors `AchievementCatalogEntry` from C66: plain `String`
/// localisation keys (not `LocalizedStringKey`) so this file stays
/// pure-core / SwiftUI-free, UI wraps at render time. Adds
/// `minRecordsThreshold` because insights drive **progressive
/// disclosure** (the user with 3 records shouldn't see seven
/// half-baked tiles).
public struct HomeInsightCatalogEntry: Equatable, Hashable, Sendable {

    public let kind: HomeInsightKind
    public let symbolName: String

    /// Short title for the grid tile / hero ("Favourite drink",
    /// "Current streak"). For hero, UI typically pairs this with
    /// the payload's `headlineKey` interpolated values.
    public let titleKey: String

    /// One-line summary for the grid tile (under the title /
    /// number). Sometimes interpolated with payload values, so the
    /// UI builder owns the formatting — the key is the template.
    public let summaryKey: String

    /// Longer descriptive copy for the detail sheet header.
    public let detailDescriptionKey: String

    /// Minimum total records required before this insight is
    /// produced. Progressive disclosure: a user with 4 records
    /// only sees insights with `minRecordsThreshold ≤ 4`. Picked
    /// per-kind to be the smallest number at which the insight
    /// stops feeling premature.
    ///
    /// **lifetime: 1** — even a single record makes "you've drunk
    /// 1 cup, $X" meaningful.
    ///
    /// **favourite{Drink, City, PlaceType}: 5** — under 5 the top
    /// item is statistical noise.
    ///
    /// **currentStreak: 2** — single day isn't a streak in
    /// common parlance.
    ///
    /// **biggestSpend: 3** — needs at least a small basket to
    /// pick a meaningful "most expensive".
    ///
    /// **bestRatedDrink: 10** — needs enough rated records that
    /// averages are robust against a single 5-star one-off.
    ///
    /// **timeOfDayPattern: 10** — under 10 a temporary morning
    /// streak can falsely dominate.
    ///
    /// **latestSip: 1** — the moment a user has logged anything,
    /// the "your latest cup" footer makes sense.
    public let minRecordsThreshold: Int
}

/// Static lookup for the 8 v1 Home insights (C67). Pairs each
/// `HomeInsightKind` with its presentation metadata + the threshold
/// the evaluator consults to decide whether to produce the insight.
public enum HomeInsightCatalog {

    public static func entry(for kind: HomeInsightKind) -> HomeInsightCatalogEntry? {
        entries.first(where: { $0.kind == kind })
    }

    /// All 8 catalog entries in their canonical declaration order.
    /// Not the order they appear on Home — that's
    /// `HomeInsightEvaluator` output (priority-ranked).
    public static let entries: [HomeInsightCatalogEntry] = [
        .init(
            kind: .lifetime,
            symbolName: "infinity",
            titleKey: "home.insights.lifetime.title",
            summaryKey: "home.insights.lifetime.summary",
            detailDescriptionKey: "home.insights.lifetime.description",
            minRecordsThreshold: 1
        ),
        .init(
            kind: .lifetimeSpend,
            symbolName: "creditcard.fill",
            titleKey: "home.insights.lifetimeSpend.title",
            summaryKey: "home.insights.lifetimeSpend.title",
            detailDescriptionKey: "home.insights.lifetimeSpend.description",
            minRecordsThreshold: 1
        ),
        .init(
            kind: .favouriteDrink,
            symbolName: "cup.and.saucer.fill",
            titleKey: "home.insights.favouriteDrink.title",
            summaryKey: "home.insights.favouriteDrink.summary",
            detailDescriptionKey: "home.insights.favouriteDrink.description",
            minRecordsThreshold: 5
        ),
        .init(
            kind: .favouriteCity,
            symbolName: "building.2.fill",
            titleKey: "home.insights.favouriteCity.title",
            summaryKey: "home.insights.favouriteCity.summary",
            detailDescriptionKey: "home.insights.favouriteCity.description",
            minRecordsThreshold: 5
        ),
        .init(
            kind: .favouritePlace,
            symbolName: "mappin.circle.fill",
            titleKey: "home.insights.favouritePlace.title",
            summaryKey: "home.insights.favouritePlace.title",
            detailDescriptionKey: "home.insights.favouritePlace.description",
            minRecordsThreshold: 5
        ),
        .init(
            kind: .currentStreak,
            symbolName: "flame.fill",
            titleKey: "home.insights.currentStreak.title",
            summaryKey: "home.insights.currentStreak.summary",
            detailDescriptionKey: "home.insights.currentStreak.description",
            minRecordsThreshold: 2
        ),
        .init(
            kind: .biggestSpend,
            symbolName: "dollarsign.circle.fill",
            titleKey: "home.insights.biggestSpend.title",
            summaryKey: "home.insights.biggestSpend.summary",
            detailDescriptionKey: "home.insights.biggestSpend.description",
            minRecordsThreshold: 3
        ),
        .init(
            kind: .bestRatedDrink,
            symbolName: "star.circle.fill",
            titleKey: "home.insights.bestRatedDrink.title",
            summaryKey: "home.insights.bestRatedDrink.summary",
            detailDescriptionKey: "home.insights.bestRatedDrink.description",
            minRecordsThreshold: 10
        ),
        .init(
            kind: .timeOfDayPattern,
            symbolName: "clock.fill",
            titleKey: "home.insights.timeOfDayPattern.title",
            summaryKey: "home.insights.timeOfDayPattern.summary",
            detailDescriptionKey: "home.insights.timeOfDayPattern.description",
            // 2026-12-20: from 5 cups, like the other "my …" tiles
            // (it still needs one part of the day to hold over half).
            minRecordsThreshold: 5
        ),
        .init(
            kind: .latestSip,
            symbolName: "clock.arrow.circlepath",
            titleKey: "home.insights.latestSip.title",
            summaryKey: "home.insights.latestSip.summary",
            detailDescriptionKey: "home.insights.latestSip.description",
            minRecordsThreshold: 1
        )
    ]
}

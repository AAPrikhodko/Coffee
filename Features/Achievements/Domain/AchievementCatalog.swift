import Foundation

/// Presentation metadata for one achievement — the things UI needs to
/// render a strip badge / detail sheet that aren't carried inside
/// `Achievement` itself (id + tier + unlockedAt + parameter).
///
/// Localisation keys are plain `String` (not `LocalizedStringKey`) so
/// this file stays UIKit/SwiftUI-free — pure-core, unit-testable from
/// `swift test`. The UI wraps them with `LocalizedStringKey(...)` at
/// render time. Same approach `GeoMapMode.localizationKey` /
/// `GeoMapStyle.localizationKey` already use.
public struct AchievementCatalogEntry: Equatable, Hashable, Sendable {

    public let id: AchievementID
    public let tier: AchievementTier

    /// SF Symbol name — strip badge, detail-sheet header. Picked from
    /// SF Symbols 5+; all ship system-wide so no Asset Catalog work
    /// is needed for v1. Phase 8 may swap to custom illustrated
    /// badges; the catalog lookup stays the same.
    public let symbolName: String

    /// Localized title key — short label ("Newcomer", "Cappuccino
    /// lover"). For `drinkLover` the UI is expected to interpolate
    /// the resolved drink-type display name from `Achievement.parameter`
    /// — the catalog's titleKey is the **template** ("achievements.drinkLover.title %@").
    public let titleKey: String

    /// Longer descriptive copy for the detail sheet. Multi-line OK.
    public let descriptionKey: String

    public init(
        id: AchievementID,
        tier: AchievementTier,
        symbolName: String,
        titleKey: String,
        descriptionKey: String
    ) {
        self.id = id
        self.tier = tier
        self.symbolName = symbolName
        self.titleKey = titleKey
        self.descriptionKey = descriptionKey
    }
}

/// Static lookup for the 8 v1 achievements (C66). Doesn't compute
/// anything — pairs each `AchievementID` with its presentation
/// metadata and exposes ordered access.
///
/// Why a free-standing namespace (not a property on `Achievement`)
/// ----------------------------------------------------------------
///
/// The evaluator (`AchievementEvaluator`) deliberately doesn't know
/// about icons / titles — it returns pure value-snapshots. UI looks
/// up the metadata here. Same separation `GeoMapMode` ↔
/// `GeoMapModeSwitcherPill` already uses: model stays pure, view
/// owns presentation.
public enum AchievementCatalog {

    /// Lookup by id. Returns `nil` only for ids that aren't shipped
    /// in v1 (every `AchievementID` case is currently mapped).
    public static func entry(for id: AchievementID) -> AchievementCatalogEntry? {
        entries.first(where: { $0.id == id })
    }

    /// All 8 catalog entries in their canonical declaration order.
    /// Not the order they appear on Home — that's
    /// `AchievementEvaluator` output (tier desc → recency desc).
    public static let entries: [AchievementCatalogEntry] = [
        .init(
            id: .newcomer,
            tier: .common,
            symbolName: "sparkles",
            titleKey: "achievements.newcomer.title",
            descriptionKey: "achievements.newcomer.description"
        ),
        .init(
            id: .experimenter,
            tier: .common,
            symbolName: "wand.and.stars",
            titleKey: "achievements.experimenter.title",
            descriptionKey: "achievements.experimenter.description"
        ),
        .init(
            id: .morningPerson,
            tier: .common,
            symbolName: "sun.horizon.fill",
            titleKey: "achievements.morningPerson.title",
            descriptionKey: "achievements.morningPerson.description"
        ),
        .init(
            id: .drinkLover,
            tier: .rare,
            symbolName: "heart.fill",
            titleKey: "achievements.drinkLover.title",
            descriptionKey: "achievements.drinkLover.description"
        ),
        .init(
            id: .streakKeeper,
            tier: .rare,
            symbolName: "flame.fill",
            titleKey: "achievements.streakKeeper.title",
            descriptionKey: "achievements.streakKeeper.description"
        ),
        .init(
            id: .bigSpender,
            tier: .rare,
            symbolName: "creditcard.fill",
            titleKey: "achievements.bigSpender.title",
            descriptionKey: "achievements.bigSpender.description"
        ),
        .init(
            id: .explorer,
            tier: .epic,
            symbolName: "mappin.and.ellipse",
            titleKey: "achievements.explorer.title",
            descriptionKey: "achievements.explorer.description"
        ),
        .init(
            id: .traveller,
            tier: .epic,
            symbolName: "airplane",
            titleKey: "achievements.traveller.title",
            descriptionKey: "achievements.traveller.description"
        )
    ]
}

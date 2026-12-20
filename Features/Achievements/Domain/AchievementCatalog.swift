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
        symbolName: String,
        titleKey: String,
        descriptionKey: String
    ) {
        self.id = id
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

    /// All 8 catalog entries in their **canonical declaration order**.
    /// Since C81 (tiers dropped), this **is** the render order on the
    /// Home strip and the All Achievements full screen — both the
    /// evaluator output and the strip iterate in this sequence so the
    /// user always sees a stable left-to-right sequence regardless of
    /// which subset is currently unlocked. Adding a new achievement
    /// = appending to this array (and adding the matching id case +
    /// rule).
    public static let entries: [AchievementCatalogEntry] = [
        .init(
            id: .newcomer,
            symbolName: "sparkles",
            titleKey: "achievements.newcomer.title",
            descriptionKey: "achievements.newcomer.description"
        ),
        .init(
            id: .experimenter,
            symbolName: "wand.and.stars",
            titleKey: "achievements.experimenter.title",
            descriptionKey: "achievements.experimenter.description"
        ),
        .init(
            id: .morningPerson,
            symbolName: "sunrise.fill",
            titleKey: "achievements.morningPerson.title",
            descriptionKey: "achievements.morningPerson.description"
        ),
        .init(
            id: .afternoonPerson,
            symbolName: "sun.max.fill",
            titleKey: "achievements.afternoonPerson.title",
            descriptionKey: "achievements.afternoonPerson.description"
        ),
        .init(
            id: .eveningPerson,
            symbolName: "moon.stars.fill",
            titleKey: "achievements.eveningPerson.title",
            descriptionKey: "achievements.eveningPerson.description"
        ),
        .init(
            id: .drinkLover,
            symbolName: "heart.fill",
            titleKey: "achievements.drinkLover.title",
            descriptionKey: "achievements.drinkLover.description"
        ),
        .init(
            id: .streakKeeper,
            symbolName: "flame.fill",
            titleKey: "achievements.streakKeeper.title",
            descriptionKey: "achievements.streakKeeper.description"
        ),
        .init(
            id: .bigSpender,
            symbolName: "creditcard.fill",
            titleKey: "achievements.bigSpender.title",
            descriptionKey: "achievements.bigSpender.description"
        ),
        .init(
            id: .explorer,
            symbolName: "mappin.and.ellipse",
            titleKey: "achievements.explorer.title",
            descriptionKey: "achievements.explorer.description"
        ),
        .init(
            id: .traveller,
            symbolName: "airplane",
            titleKey: "achievements.traveller.title",
            descriptionKey: "achievements.traveller.description"
        )
    ]
}

extension AchievementCatalog {
    /// Stable render order as `[AchievementID]` — used by the
    /// evaluator's final sort and by the full-screen grid to lay
    /// out tiles deterministically. Computed once at type init.
    public static let orderedIDs: [AchievementID] = entries.map(\.id)

    /// 0-based index of `id` in the render order. Returns
    /// `Int.max` for unknown ids so unknown ids sink to the end
    /// (defensive — every shipped id is in the catalog, this is
    /// belt-and-braces for future Remote-Config-driven additions
    /// that haven't synced yet).
    public static func renderIndex(_ id: AchievementID) -> Int {
        orderedIDs.firstIndex(of: id) ?? .max
    }
}

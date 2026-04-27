import Foundation

/// A drink type from the bundled catalog (espresso, latte, mocha, ...).
///
/// Records reference a drink type by its stable string `id` rather than by
/// embedding the struct — that keeps Firestore documents small and lets us
/// rename/translate the catalog without touching old records.
///
/// Named `CatalogDrinkType` to coexist with the legacy `Model/DrinkType`
/// enum during Phase 2 transition. Once the legacy `Record` is removed
/// (commit C21), this type takes over the unprefixed name.
public struct CatalogDrinkType: Equatable, Hashable, Identifiable, Codable, Sendable {
    /// Stable id used everywhere as a foreign key (e.g. `"espresso"`,
    /// `"flatWhite"`). Lowercase camelCase — no spaces, no localisation.
    public let id: String

    /// Optional name of an asset catalog imageset shipped with the app
    /// (e.g. `"Espresso"`). When present, UI prefers this over the SF
    /// Symbol fallback. Phase 0.5.5 commits us to keeping the existing
    /// PNGs and adding SF Symbol fallback for new drinks (`mocha`,
    /// `cortado`) until proper artwork lands.
    public let iconAssetName: String?

    /// SF Symbol name used as a fallback when `iconAssetName` is `nil` or
    /// the imageset is missing. Always populated.
    public let sfSymbolName: String

    /// Reserved for the freemium split (Phase 0.1.5). Phase 2 always
    /// stores `false`; the field exists so future drinks can be paywalled
    /// without a schema change.
    public let isPremium: Bool

    public init(
        id: String,
        iconAssetName: String?,
        sfSymbolName: String,
        isPremium: Bool
    ) {
        self.id = id
        self.iconAssetName = iconAssetName
        self.sfSymbolName = sfSymbolName
        self.isPremium = isPremium
    }
}

extension CatalogDrinkType {
    /// Localisation key resolved through `Localizable.xcstrings`. Format:
    /// `catalog.drink.<id>` — matches the keys hand-added in C18.
    public var localizationKey: String { "catalog.drink.\(id)" }

    /// Localised user-facing name. Routes through `NSLocalizedString` so
    /// the same value is usable from non-SwiftUI contexts (view models,
    /// services, tests). SwiftUI views can use `LocalizedStringKey(localizationKey)`
    /// directly if they prefer.
    public var displayName: String {
        NSLocalizedString(localizationKey, comment: "Drink type display name")
    }
}

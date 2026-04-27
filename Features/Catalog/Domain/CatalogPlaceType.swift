import Foundation

/// A place type from the bundled catalog (cafe, restaurant, hotel, ...).
///
/// Each entry carries an SF Symbol for use in modern Design System
/// surfaces and a single emoji for compact contexts (map markers,
/// notifications). Records reference a place type by stable `id`.
///
/// Named `CatalogPlaceType` to coexist with the legacy `Model/PlaceType`
/// enum during Phase 2 transition.
public struct CatalogPlaceType: Equatable, Hashable, Identifiable, Codable, Sendable {
    /// Stable id (`"cafe"`, `"trainStation"`, ...) — lowercase camelCase.
    public let id: String

    /// Primary icon for Design System surfaces. Always an SF Symbol name.
    public let sfSymbolName: String

    /// Single-character emoji fallback for map pins, push notifications
    /// and other compact contexts where SF Symbols are awkward.
    public let emoji: String

    /// Reserved for the freemium split. Phase 2 always stores `false`.
    public let isPremium: Bool

    public init(id: String, sfSymbolName: String, emoji: String, isPremium: Bool) {
        self.id = id
        self.sfSymbolName = sfSymbolName
        self.emoji = emoji
        self.isPremium = isPremium
    }
}

extension CatalogPlaceType {
    public var localizationKey: String { "catalog.place.\(id)" }

    public var displayName: String {
        NSLocalizedString(localizationKey, comment: "Place type display name")
    }
}

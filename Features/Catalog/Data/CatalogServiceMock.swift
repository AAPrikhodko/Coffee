import Foundation

/// In-memory `CatalogService` used by SwiftUI previews and unit tests.
///
/// Construct one with `.preview` for the default sample data, or pass a
/// hand-crafted `AppCatalogs` to drive specific scenarios (empty catalog,
/// premium-only items, etc.).
public struct CatalogServiceMock: CatalogService {

    public var catalogs: AppCatalogs

    /// Errors to throw on the next `load()` call. Lets tests exercise
    /// the error-handling code paths without touching the bundle.
    public var failure: Error?

    public init(catalogs: AppCatalogs = .preview, failure: Error? = nil) {
        self.catalogs = catalogs
        self.failure = failure
    }

    public func load() throws -> AppCatalogs {
        if let failure { throw failure }
        return catalogs
    }
}

extension AppCatalogs {
    /// Canonical sample catalog used by previews. Mirrors the bundled
    /// JSON closely enough that screens look "real" in Xcode previews
    /// without paying the cost of decoding files.
    public static let preview: AppCatalogs = AppCatalogs(
        drinkTypes: [
            CatalogDrinkType(id: "espresso", iconAssetName: "Espresso", sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "americano", iconAssetName: "americano", sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "cappuccino", iconAssetName: "Cappuccino", sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "latte", iconAssetName: "Latte", sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "macchiato", iconAssetName: "macchiato", sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "flatWhite", iconAssetName: "Flat White", sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "mocha", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "cortado", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false)
        ],
        drinkSizes: [
            CatalogDrinkSize(id: "ml50", volumeML: 50, isPremium: false),
            CatalogDrinkSize(id: "ml100", volumeML: 100, isPremium: false),
            CatalogDrinkSize(id: "ml150", volumeML: 150, isPremium: false),
            CatalogDrinkSize(id: "ml200", volumeML: 200, isPremium: false),
            CatalogDrinkSize(id: "ml250", volumeML: 250, isPremium: false),
            CatalogDrinkSize(id: "ml300", volumeML: 300, isPremium: false),
            CatalogDrinkSize(id: "ml350", volumeML: 350, isPremium: false),
            CatalogDrinkSize(id: "ml400", volumeML: 400, isPremium: false),
            CatalogDrinkSize(id: "ml450", volumeML: 450, isPremium: false),
            CatalogDrinkSize(id: "ml500", volumeML: 500, isPremium: false)
        ],
        placeTypes: [
            CatalogPlaceType(id: "cafe", sfSymbolName: "cup.and.saucer.fill", emoji: "☕️", isPremium: false),
            CatalogPlaceType(id: "restaurant", sfSymbolName: "fork.knife", emoji: "🍽️", isPremium: false),
            CatalogPlaceType(id: "bar", sfSymbolName: "wineglass.fill", emoji: "🍸", isPremium: false),
            CatalogPlaceType(id: "hotel", sfSymbolName: "bed.double.fill", emoji: "🏨", isPremium: false),
            CatalogPlaceType(id: "airport", sfSymbolName: "airplane", emoji: "✈️", isPremium: false),
            CatalogPlaceType(id: "trainStation", sfSymbolName: "tram.fill", emoji: "🚆", isPremium: false),
            CatalogPlaceType(id: "office", sfSymbolName: "building.2.fill", emoji: "🏢", isPremium: false),
            CatalogPlaceType(id: "home", sfSymbolName: "house.fill", emoji: "🏠", isPremium: false),
            CatalogPlaceType(id: "park", sfSymbolName: "tree.fill", emoji: "🌳", isPremium: false),
            CatalogPlaceType(id: "other", sfSymbolName: "mappin.and.ellipse", emoji: "📍", isPremium: false)
        ]
    )
}

import Foundation

/// Reads catalogs from JSON files bundled inside the app.
///
/// Each catalog is a separate file (`drink_types.json`, `drink_sizes.json`,
/// `place_types.json`) wrapped in a versioned envelope:
///
/// ```json
/// { "version": 1, "items": [...] }
/// ```
///
/// The `version` field is reserved for future migrations — Phase 2 only
/// reads `items`. Decoding failures throw `CatalogServiceError`; structural
/// issues (empty catalog, duplicate id) throw `AppCatalogs.ValidationError`.
public struct BundledCatalogService: CatalogService {

    private let bundle: Bundle

    /// - Parameter bundle: The bundle containing the catalog JSON files.
    ///   Defaults to the bundle hosting `BundleAnchor` — this resolves to
    ///   the main app bundle in production *and* in unit tests (where
    ///   `Bundle.main` would otherwise be the xctest runner). Tests
    ///   targeting custom JSON pass a hand-built bundle.
    public init(bundle: Bundle = Bundle(for: BundleAnchor.self)) {
        self.bundle = bundle
    }

    public func load() throws -> AppCatalogs {
        let drinkTypes: [CatalogDrinkType] = try decode(fileName: "drink_types")
        let drinkSizes: [CatalogDrinkSize] = try decode(fileName: "drink_sizes")
        let placeTypes: [CatalogPlaceType] = try decode(fileName: "place_types")

        let catalogs = AppCatalogs(
            drinkTypes: drinkTypes,
            drinkSizes: drinkSizes,
            placeTypes: placeTypes
        )
        try catalogs.validate()
        return catalogs
    }

    private func decode<Item: Decodable>(fileName: String) throws -> [Item] {
        guard let url = bundle.url(forResource: fileName, withExtension: "json") else {
            throw CatalogServiceError.resourceMissing(fileName: fileName)
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw CatalogServiceError.decodingFailed(fileName: fileName, message: String(describing: error))
        }
        do {
            let file = try JSONDecoder().decode(CatalogFile<Item>.self, from: data)
            return file.items
        } catch {
            throw CatalogServiceError.decodingFailed(fileName: fileName, message: String(describing: error))
        }
    }

    /// Versioned JSON envelope. The `version` field is read but currently
    /// unused — keeps the door open for future schema migrations without
    /// touching the file format.
    private struct CatalogFile<Item: Decodable>: Decodable {
        let version: Int
        let items: [Item]
    }
}

/// Empty marker class used purely as a `Bundle(for:)` anchor so the
/// default bundle always resolves to the app target — both in the live
/// app and in unit tests with a host application. Public for use as
/// the default-argument expression of `BundledCatalogService.init`.
public final class BundleAnchor {}

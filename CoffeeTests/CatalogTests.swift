import XCTest
@testable import Coffee

// MARK: - AppCatalogs lookup + validation

final class AppCatalogsTests: XCTestCase {

    func test_lookup_returnsItemByID() {
        let catalogs = AppCatalogs.preview
        XCTAssertEqual(catalogs.drinkType(id: "espresso")?.id, "espresso")
        XCTAssertEqual(catalogs.drinkSize(id: "ml100")?.volumeML, 100)
        XCTAssertEqual(catalogs.placeType(id: "cafe")?.emoji, "☕️")
    }

    func test_lookup_returnsNilForUnknownID() {
        let catalogs = AppCatalogs.preview
        XCTAssertNil(catalogs.drinkType(id: "unknownDrink"))
        XCTAssertNil(catalogs.drinkSize(id: "ml9999"))
        XCTAssertNil(catalogs.placeType(id: "spaceport"))
    }

    func test_validate_passesForPreviewCatalogs() {
        XCTAssertNoThrow(try AppCatalogs.preview.validate())
    }

    func test_validate_throwsForEmptyCatalog() {
        let catalogs = AppCatalogs(
            drinkTypes: [],
            drinkSizes: AppCatalogs.preview.drinkSizes,
            placeTypes: AppCatalogs.preview.placeTypes
        )
        XCTAssertThrowsError(try catalogs.validate()) { error in
            XCTAssertEqual(error as? AppCatalogs.ValidationError, .emptyCatalog(name: "drinkTypes"))
        }
    }

    func test_validate_throwsForDuplicateID() {
        let dup = CatalogPlaceType(id: "cafe", sfSymbolName: "x", emoji: "x", isPremium: false)
        let catalogs = AppCatalogs(
            drinkTypes: AppCatalogs.preview.drinkTypes,
            drinkSizes: AppCatalogs.preview.drinkSizes,
            placeTypes: AppCatalogs.preview.placeTypes + [dup]
        )
        XCTAssertThrowsError(try catalogs.validate()) { error in
            XCTAssertEqual(error as? AppCatalogs.ValidationError, .duplicateID(catalog: "placeTypes", id: "cafe"))
        }
    }

    func test_validate_throwsForInvalidID() {
        let badIDs = ["", "Espresso", "_drink", "1coffee", "drink with spaces"]
        for badID in badIDs {
            let bad = CatalogDrinkType(id: badID, iconAssetName: nil, sfSymbolName: "x", isPremium: false)
            let catalogs = AppCatalogs(
                drinkTypes: [bad],
                drinkSizes: AppCatalogs.preview.drinkSizes,
                placeTypes: AppCatalogs.preview.placeTypes
            )
            XCTAssertThrowsError(try catalogs.validate(), "id '\(badID)' should fail") { error in
                if case .invalidID(let catalog, let id)? = error as? AppCatalogs.ValidationError {
                    XCTAssertEqual(catalog, "drinkTypes")
                    XCTAssertEqual(id, badID)
                } else {
                    XCTFail("expected .invalidID, got \(error)")
                }
            }
        }
    }
}

// MARK: - CatalogDrinkSize formatting

final class CatalogDrinkSizeTests: XCTestCase {

    func test_displayName_includesNumericValue() {
        let size = CatalogDrinkSize(id: "ml200", volumeML: 200, isPremium: false)
        // Locale-dependent: "200 ml" / "200 мл" — but always contains the
        // numeric value. We assert the digits because the unit symbol
        // varies between en/ru/de.
        XCTAssertTrue(size.displayName.contains("200"), "displayName \(size.displayName) should contain 200")
    }
}

// MARK: - Localization keys

final class CatalogLocalizationKeyTests: XCTestCase {

    func test_drinkType_localizationKeyFormat() {
        let drink = CatalogDrinkType(id: "americano", iconAssetName: nil, sfSymbolName: "x", isPremium: false)
        XCTAssertEqual(drink.localizationKey, "catalog.drink.americano")
    }

    func test_placeType_localizationKeyFormat() {
        let place = CatalogPlaceType(id: "trainStation", sfSymbolName: "x", emoji: "x", isPremium: false)
        XCTAssertEqual(place.localizationKey, "catalog.place.trainStation")
    }

    func test_drinkType_displayName_resolvesViaLocalizable() {
        // Sanity check: the localised string should not equal the key
        // itself for an id that exists in Localizable.xcstrings.
        let drink = CatalogDrinkType(id: "espresso", iconAssetName: nil, sfSymbolName: "x", isPremium: false)
        XCTAssertNotEqual(drink.displayName, drink.localizationKey)
    }
}

// MARK: - BundledCatalogService

final class BundledCatalogServiceTests: XCTestCase {

    func test_load_fromAppBundle_returnsAllCatalogs() throws {
        let service = BundledCatalogService()
        let catalogs = try service.load()

        XCTAssertEqual(catalogs.drinkTypes.count, 8, "Phase 0.3.5 fixed 8 seeded drink types")
        XCTAssertEqual(catalogs.drinkSizes.count, 10)
        XCTAssertEqual(catalogs.placeTypes.count, 10, "Phase 0.3.6 fixed 10 seeded place types")

        XCTAssertTrue(catalogs.drinkTypes.contains { $0.id == "mocha" })
        XCTAssertTrue(catalogs.drinkTypes.contains { $0.id == "cortado" })
        XCTAssertTrue(catalogs.placeTypes.contains { $0.id == "trainStation" })
        XCTAssertTrue(catalogs.placeTypes.contains { $0.id == "airport" })
    }

    func test_load_fromAppBundle_passesValidation() throws {
        let service = BundledCatalogService()
        let catalogs = try service.load()
        XCTAssertNoThrow(try catalogs.validate())
    }

    func test_load_throwsResourceMissing_forEmptyBundle() {
        // An empty `Bundle()` instance has no resources at all — every
        // file lookup returns nil. Verifies the missing-file error path
        // without needing a custom bundle on disk.
        let service = BundledCatalogService(bundle: Bundle())
        XCTAssertThrowsError(try service.load()) { error in
            guard case CatalogServiceError.resourceMissing(let name)? = error as? CatalogServiceError else {
                XCTFail("expected .resourceMissing, got \(error)")
                return
            }
            // First catalog requested is drink_types — that's the one
            // that should fail first.
            XCTAssertEqual(name, "drink_types")
        }
    }
}

// MARK: - CatalogServiceMock

final class CatalogServiceMockTests: XCTestCase {

    func test_mock_returnsConfiguredCatalogs() throws {
        let mock = CatalogServiceMock(catalogs: .preview)
        let result = try mock.load()
        XCTAssertEqual(result, .preview)
    }

    func test_mock_throwsConfiguredFailure() {
        struct DummyError: Error, Equatable {}
        let mock = CatalogServiceMock(catalogs: .preview, failure: DummyError())
        XCTAssertThrowsError(try mock.load()) { error in
            XCTAssertNotNil(error as? DummyError)
        }
    }
}

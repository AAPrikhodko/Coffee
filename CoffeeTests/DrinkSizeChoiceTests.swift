import XCTest
@testable import Coffee

final class DrinkSizeChoiceTests: XCTestCase {

    private let catalog = AppCatalogs.preview
    private let custom = UserDrinkSize(
        id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
        volumeML: 333,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    // MARK: - resolve

    func test_resolve_findsSystemSizeByID() {
        guard let firstSystemID = catalog.drinkSizes.first?.id else {
            return XCTFail("Catalog has no system sizes")
        }
        let resolved = DrinkSizeChoice.resolve(
            id: firstSystemID,
            systemCatalog: catalog,
            customDrinkSizes: []
        )
        guard case .system(let size) = resolved else {
            return XCTFail("Expected .system, got \(String(describing: resolved))")
        }
        XCTAssertEqual(size.id, firstSystemID)
    }

    func test_resolve_findsCustomSizeByUUID() {
        let resolved = DrinkSizeChoice.resolve(
            id: custom.id.uuidString,
            systemCatalog: catalog,
            customDrinkSizes: [custom]
        )
        guard case .custom(let size) = resolved else {
            return XCTFail("Expected .custom, got \(String(describing: resolved))")
        }
        XCTAssertEqual(size, custom)
    }

    func test_resolve_returnsNilForUnknownID() {
        let resolved = DrinkSizeChoice.resolve(
            id: "ghost",
            systemCatalog: catalog,
            customDrinkSizes: [custom]
        )
        XCTAssertNil(resolved)
    }

    func test_resolve_prefersSystemWhenIdsCollideHypothetically() {
        guard let firstSystemID = catalog.drinkSizes.first?.id else {
            return XCTFail("Catalog has no system sizes")
        }
        let resolved = DrinkSizeChoice.resolve(
            id: firstSystemID,
            systemCatalog: catalog,
            customDrinkSizes: [custom]
        )
        guard case .system = resolved else {
            return XCTFail("System catalog must take precedence in resolution order")
        }
    }

    // MARK: - id / stableID / volumeML

    func test_stableID_systemReturnsCatalogID() {
        guard let firstSystem = catalog.drinkSizes.first else {
            return XCTFail("Catalog has no system sizes")
        }
        let choice = DrinkSizeChoice.system(firstSystem)
        XCTAssertEqual(choice.stableID, firstSystem.id)
    }

    func test_stableID_customReturnsUUIDString() {
        let choice = DrinkSizeChoice.custom(custom)
        XCTAssertEqual(choice.stableID, custom.id.uuidString)
    }

    func test_id_namespacesSystemAndCustom() {
        guard let firstSystem = catalog.drinkSizes.first else {
            return XCTFail("Catalog has no system sizes")
        }
        let system = DrinkSizeChoice.system(firstSystem)
        let user = DrinkSizeChoice.custom(custom)
        XCTAssertNotEqual(system.id, user.id)
        XCTAssertTrue(system.id.hasPrefix("system:"))
        XCTAssertTrue(user.id.hasPrefix("custom:"))
    }

    func test_volumeML_returnsUnderlyingValue() {
        let customChoice = DrinkSizeChoice.custom(custom)
        XCTAssertEqual(customChoice.volumeML, custom.volumeML)
        XCTAssertFalse(customChoice.displayName.isEmpty)
        XCTAssertTrue(customChoice.isCustom)
    }
}

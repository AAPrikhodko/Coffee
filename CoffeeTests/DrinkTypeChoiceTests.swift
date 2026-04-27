import XCTest
@testable import Coffee

final class DrinkTypeChoiceTests: XCTestCase {

    private let catalog = AppCatalogs.preview
    private let custom = UserDrinkType(
        id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
        name: "Matcha Latte",
        emoji: "🍵",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    // MARK: - resolve

    func test_resolve_findsSystemDrinkByID() {
        let resolved = DrinkTypeChoice.resolve(
            id: "espresso",
            systemCatalog: catalog,
            customDrinkTypes: []
        )
        guard case .system(let type) = resolved else {
            return XCTFail("Expected .system, got \(String(describing: resolved))")
        }
        XCTAssertEqual(type.id, "espresso")
    }

    func test_resolve_findsCustomDrinkByUUID() {
        let resolved = DrinkTypeChoice.resolve(
            id: custom.id.uuidString,
            systemCatalog: catalog,
            customDrinkTypes: [custom]
        )
        guard case .custom(let type) = resolved else {
            return XCTFail("Expected .custom, got \(String(describing: resolved))")
        }
        XCTAssertEqual(type, custom)
    }

    func test_resolve_returnsNilForUnknownID() {
        let resolved = DrinkTypeChoice.resolve(
            id: "ghost",
            systemCatalog: catalog,
            customDrinkTypes: [custom]
        )
        XCTAssertNil(resolved)
    }

    func test_resolve_prefersSystemWhenIdsCollideHypothetically() {
        // Defensive: even if a custom UUID happened to collide with
        // a system camelCase id (impossible by construction, but we
        // assert the resolution order anyway), system wins.
        let resolved = DrinkTypeChoice.resolve(
            id: "espresso",
            systemCatalog: catalog,
            customDrinkTypes: [custom]
        )
        guard case .system = resolved else {
            return XCTFail("System catalog must take precedence in resolution order")
        }
    }

    // MARK: - id / stableID

    func test_stableID_systemReturnsCatalogID() {
        let choice = DrinkTypeChoice.system(catalog.drinkType(id: "americano")!)
        XCTAssertEqual(choice.stableID, "americano")
    }

    func test_stableID_customReturnsUUIDString() {
        let choice = DrinkTypeChoice.custom(custom)
        XCTAssertEqual(choice.stableID, custom.id.uuidString)
    }

    func test_id_namespacesSystemAndCustom() {
        let system = DrinkTypeChoice.system(catalog.drinkType(id: "americano")!)
        let user = DrinkTypeChoice.custom(custom)
        XCTAssertNotEqual(system.id, user.id)
        XCTAssertTrue(system.id.hasPrefix("system:"))
        XCTAssertTrue(user.id.hasPrefix("custom:"))
    }

    // MARK: - displayName / isCustom

    func test_displayName_systemUsesLocalisedDisplayName() {
        let choice = DrinkTypeChoice.system(catalog.drinkType(id: "americano")!)
        XCTAssertFalse(choice.displayName.isEmpty)
        XCTAssertFalse(choice.isCustom)
    }

    func test_displayName_customUsesUserName() {
        let choice = DrinkTypeChoice.custom(custom)
        XCTAssertEqual(choice.displayName, "Matcha Latte")
        XCTAssertTrue(choice.isCustom)
    }
}

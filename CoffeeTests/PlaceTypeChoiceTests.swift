import XCTest
@testable import Coffee

final class PlaceTypeChoiceTests: XCTestCase {

    private let catalog = AppCatalogs.preview
    private let custom = UserPlaceType(
        id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
        name: "Beach kiosk",
        emoji: "🏖️",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    // MARK: - resolve

    func test_resolve_findsSystemPlaceByID() {
        let resolved = PlaceTypeChoice.resolve(
            id: "cafe",
            systemCatalog: catalog,
            customPlaceTypes: []
        )
        guard case .system(let type) = resolved else {
            return XCTFail("Expected .system, got \(String(describing: resolved))")
        }
        XCTAssertEqual(type.id, "cafe")
    }

    func test_resolve_findsCustomPlaceByUUID() {
        let resolved = PlaceTypeChoice.resolve(
            id: custom.id.uuidString,
            systemCatalog: catalog,
            customPlaceTypes: [custom]
        )
        guard case .custom(let type) = resolved else {
            return XCTFail("Expected .custom, got \(String(describing: resolved))")
        }
        XCTAssertEqual(type, custom)
    }

    func test_resolve_returnsNilForUnknownID() {
        let resolved = PlaceTypeChoice.resolve(
            id: "ghost",
            systemCatalog: catalog,
            customPlaceTypes: [custom]
        )
        XCTAssertNil(resolved)
    }

    func test_resolve_prefersSystemWhenIdsCollideHypothetically() {
        // Same defensive resolution-order check as in
        // `DrinkTypeChoiceTests` — the catalog wins regardless of
        // what the user has saved client-side.
        let resolved = PlaceTypeChoice.resolve(
            id: "cafe",
            systemCatalog: catalog,
            customPlaceTypes: [custom]
        )
        guard case .system = resolved else {
            return XCTFail("System catalog must take precedence in resolution order")
        }
    }

    // MARK: - id / stableID

    func test_stableID_systemReturnsCatalogID() {
        let choice = PlaceTypeChoice.system(catalog.placeType(id: "office")!)
        XCTAssertEqual(choice.stableID, "office")
    }

    func test_stableID_customReturnsUUIDString() {
        let choice = PlaceTypeChoice.custom(custom)
        XCTAssertEqual(choice.stableID, custom.id.uuidString)
    }

    func test_id_namespacesSystemAndCustom() {
        let system = PlaceTypeChoice.system(catalog.placeType(id: "office")!)
        let user = PlaceTypeChoice.custom(custom)
        XCTAssertNotEqual(system.id, user.id)
        XCTAssertTrue(system.id.hasPrefix("system:"))
        XCTAssertTrue(user.id.hasPrefix("custom:"))
    }

    // MARK: - displayName / isCustom

    func test_displayName_systemUsesLocalisedDisplayName() {
        let choice = PlaceTypeChoice.system(catalog.placeType(id: "office")!)
        XCTAssertFalse(choice.displayName.isEmpty)
        XCTAssertFalse(choice.isCustom)
    }

    func test_displayName_customUsesUserName() {
        let choice = PlaceTypeChoice.custom(custom)
        XCTAssertEqual(choice.displayName, "Beach kiosk")
        XCTAssertTrue(choice.isCustom)
    }
}

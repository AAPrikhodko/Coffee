import XCTest
@testable import Coffee

/// VM-level tests for the Free/Premium gate (Phase 3 / C35).
///
/// Two surfaces matter here:
///
/// 1. `requestPresentAddCustomSheet(_:)` — the picker `+` button
///    seam. At the limit, must populate `paywallBlock` and refuse
///    to open the add sheet.
/// 2. `addCustomXxx(...)` — the persistence seam. Must enforce the
///    same gate as defense-in-depth (Siri/deep-link bypass story).
@MainActor
final class AddRecordViewModelEntitlementsTests: XCTestCase {

    private static let userID = "u1"
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)

    // MARK: - Drink type

    func test_requestPresentSheet_allowsBelowLimit() async {
        let vm = makeFreeVM()

        XCTAssertTrue(vm.requestPresentAddCustomSheet(.drinkType))
        XCTAssertNil(vm.paywallBlock)
    }

    func test_requestPresentSheet_blocksAtDrinkTypeLimit() async {
        let vm = await makeFreeVMAtCustomDrinkLimit()

        let allowed = vm.requestPresentAddCustomSheet(.drinkType)

        XCTAssertFalse(allowed)
        XCTAssertEqual(
            vm.paywallBlock,
            .customLimitReached(kind: .drinkType, limit: 3, current: 3)
        )
    }

    func test_addCustomDrinkType_blocksAtLimit() async {
        let vm = await makeFreeVMAtCustomDrinkLimit()

        let ok = await vm.addCustomDrinkType(name: "Mocha", emoji: "☕")

        XCTAssertFalse(ok)
        // Repository was not touched — count stays at 3.
        XCTAssertEqual(vm.customDrinkTypes.count, 3)
        XCTAssertEqual(
            vm.paywallBlock,
            .customLimitReached(kind: .drinkType, limit: 3, current: 3)
        )
    }

    func test_addCustomDrinkType_validatesBeforeGating() async {
        // A Free user at the cap who submits an invalid name should
        // see the validation error first — paywall would be
        // misleading copy.
        let vm = await makeFreeVMAtCustomDrinkLimit()

        let ok = await vm.addCustomDrinkType(name: "", emoji: "☕")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customDrinkTypeError, .nameEmpty)
        XCTAssertNil(vm.paywallBlock)
    }

    func test_deleteFreesSlot_thenAddSucceeds() async {
        let repo = InMemoryUserDrinkTypeRepository()
        let vm = makeFreeVM(userDrinkTypeRepository: repo)

        // Fill to limit — the live VM treats `add` as optimistic
        // so post-await counts are accurate without an observation
        // pump.
        for i in 1...3 {
            _ = await vm.addCustomDrinkType(name: "Drink \(i)", emoji: "☕")
        }
        XCTAssertEqual(vm.customDrinkTypes.count, 3)

        let firstID = vm.customDrinkTypes.first!.id
        await vm.deleteCustomDrinkType(id: firstID)
        XCTAssertEqual(vm.customDrinkTypes.count, 2)

        // Now the gate should reopen.
        XCTAssertTrue(vm.requestPresentAddCustomSheet(.drinkType))
        let ok = await vm.addCustomDrinkType(name: "New", emoji: "🍵")
        XCTAssertTrue(ok)
    }

    // MARK: - Drink size

    func test_requestPresentSheet_blocksAtDrinkSizeLimit() async {
        let vm = await makeFreeVMAtCustomSizeLimit()

        XCTAssertFalse(vm.requestPresentAddCustomSheet(.drinkSize))
        XCTAssertEqual(
            vm.paywallBlock,
            .customLimitReached(kind: .drinkSize, limit: 3, current: 3)
        )
    }

    func test_addCustomDrinkSize_dedupTakesPrecedenceOverGate() async {
        // Smart-dedup behaviour from C33 must beat the Free gate:
        // re-adding an existing volume is a silent select, not a
        // paywall trigger.
        let repo = InMemoryUserDrinkSizeRepository()
        let vm = makeFreeVM(userDrinkSizeRepository: repo)

        // Use non-system volumes (not in `appCatalogs.drinkSizes`)
        // so the smart-dedup doesn't immediately match against the
        // bundled catalog and skip our custom-side gate.
        _ = await vm.addCustomDrinkSize(volumeML: 333)
        _ = await vm.addCustomDrinkSize(volumeML: 444)
        _ = await vm.addCustomDrinkSize(volumeML: 555)
        XCTAssertEqual(vm.customDrinkSizes.count, 3)

        // Re-adding 333ml → returns true (auto-select), no paywall.
        let ok = await vm.addCustomDrinkSize(volumeML: 333)
        XCTAssertTrue(ok)
        XCTAssertNil(vm.paywallBlock)
        XCTAssertEqual(vm.customDrinkSizes.count, 3)
    }

    func test_addCustomDrinkSize_brandNewVolumeAtLimitTriggersPaywall() async {
        let vm = await makeFreeVMAtCustomSizeLimit()

        // 1234ml is not in the bundled catalog and not in our test
        // setup's custom sizes — guarantees neither dedup branch
        // fires, so we hit the gate.
        let ok = await vm.addCustomDrinkSize(volumeML: 1234)

        XCTAssertFalse(ok)
        XCTAssertEqual(
            vm.paywallBlock,
            .customLimitReached(kind: .drinkSize, limit: 3, current: 3)
        )
    }

    // MARK: - Place type

    func test_requestPresentSheet_blocksAtPlaceTypeLimit() async {
        let vm = await makeFreeVMAtCustomPlaceLimit()

        XCTAssertFalse(vm.requestPresentAddCustomSheet(.placeType))
        XCTAssertEqual(
            vm.paywallBlock,
            .customLimitReached(kind: .placeType, limit: 3, current: 3)
        )
    }

    func test_addCustomPlaceType_blocksAtLimit() async {
        let vm = await makeFreeVMAtCustomPlaceLimit()

        let ok = await vm.addCustomPlaceType(name: "Beach", emoji: "🏖️")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customPlaceTypes.count, 3)
        XCTAssertNotNil(vm.paywallBlock)
    }

    // MARK: - Premium

    func test_premium_skipsGateOnAllKinds() async {
        let vm = makeVM(entitlementsService: PremiumEntitlementsService())

        // Adding many entities of every kind never trips the gate.
        for i in 1...5 {
            _ = await vm.addCustomDrinkType(name: "D\(i)", emoji: "☕")
        }
        XCTAssertEqual(vm.customDrinkTypes.count, 5)

        // Non-system volumes — see `addCustomDrinkSize` for why.
        for vol in [111, 222, 333, 444, 555] {
            _ = await vm.addCustomDrinkSize(volumeML: vol)
        }
        XCTAssertEqual(vm.customDrinkSizes.count, 5)

        for i in 1...5 {
            _ = await vm.addCustomPlaceType(name: "P\(i)", emoji: "🏠")
        }
        XCTAssertEqual(vm.customPlaceTypes.count, 5)

        XCTAssertNil(vm.paywallBlock)
    }

    func test_premium_isPremiumPropagatesToVM() {
        let vm = makeVM(entitlementsService: PremiumEntitlementsService())
        XCTAssertTrue(vm.isPremium)
    }

    func test_premium_limitIsProtectiveCapOnVM() {
        let vm = makeVM(entitlementsService: PremiumEntitlementsService())
        for kind in CustomEntityKind.allCases {
            XCTAssertEqual(vm.customEntityLimit(kind), kind.protectiveCap)
        }
    }

    // MARK: - Launch (1.0)

    func test_launch_atProtectiveCap_blocksWithoutPaywall() async {
        let vm = makeVM(entitlementsService: LaunchEntitlementsService())
        let cap = CustomEntityKind.drinkSize.protectiveCap
        for vol in (0..<cap).map({ 601 + $0 * 7 }) {
            _ = await vm.addCustomDrinkSize(volumeML: vol)
        }
        XCTAssertEqual(vm.customDrinkSizes.count, cap)
        XCTAssertFalse(vm.canAddCustomEntity(.drinkSize))

        XCTAssertFalse(vm.requestPresentAddCustomSheet(.drinkSize))
        let ok = await vm.addCustomDrinkSize(volumeML: 999)

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customDrinkSizes.count, cap)
        XCTAssertNil(vm.paywallBlock)
    }

    func test_launch_belowCap_canAdd() {
        let vm = makeVM(entitlementsService: LaunchEntitlementsService())
        XCTAssertTrue(vm.canAddCustomEntity(.drinkType))
        XCTAssertTrue(vm.requestPresentAddCustomSheet(.drinkType))
        XCTAssertNil(vm.paywallBlock)
    }

    // MARK: - Counter accessors

    func test_customEntityCount_tracksLiveArrays() async {
        let vm = makeFreeVM()

        XCTAssertEqual(vm.customEntityCount(.drinkType), 0)
        XCTAssertEqual(vm.customEntityCount(.drinkSize), 0)
        XCTAssertEqual(vm.customEntityCount(.placeType), 0)

        _ = await vm.addCustomDrinkType(name: "Mocha", emoji: "☕")
        _ = await vm.addCustomDrinkSize(volumeML: 333)
        _ = await vm.addCustomPlaceType(name: "Home", emoji: "🏠")

        XCTAssertEqual(vm.customEntityCount(.drinkType), 1)
        XCTAssertEqual(vm.customEntityCount(.drinkSize), 1)
        XCTAssertEqual(vm.customEntityCount(.placeType), 1)
    }

    // MARK: - Dismiss

    func test_dismissPaywall_clearsBlock() async {
        let vm = await makeFreeVMAtCustomDrinkLimit()
        _ = vm.requestPresentAddCustomSheet(.drinkType)
        XCTAssertNotNil(vm.paywallBlock)

        vm.dismissPaywall()

        XCTAssertNil(vm.paywallBlock)
    }

    // MARK: - Helpers

    private func makeFreeVM(
        userDrinkTypeRepository: UserDrinkTypeRepository = InMemoryUserDrinkTypeRepository(),
        userDrinkSizeRepository: UserDrinkSizeRepository = InMemoryUserDrinkSizeRepository(),
        userPlaceTypeRepository: UserPlaceTypeRepository = InMemoryUserPlaceTypeRepository()
    ) -> AddRecordViewModel {
        makeVM(
            userDrinkTypeRepository: userDrinkTypeRepository,
            userDrinkSizeRepository: userDrinkSizeRepository,
            userPlaceTypeRepository: userPlaceTypeRepository,
            entitlementsService: FreeEntitlementsService()
        )
    }

    private func makeVM(
        userDrinkTypeRepository: UserDrinkTypeRepository = InMemoryUserDrinkTypeRepository(),
        userDrinkSizeRepository: UserDrinkSizeRepository = InMemoryUserDrinkSizeRepository(),
        userPlaceTypeRepository: UserPlaceTypeRepository = InMemoryUserPlaceTypeRepository(),
        entitlementsService: EntitlementsService = FreeEntitlementsService()
    ) -> AddRecordViewModel {
        AddRecordViewModel(
            userID: Self.userID,
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            userDrinkTypeRepository: userDrinkTypeRepository,
            userDrinkSizeRepository: userDrinkSizeRepository,
            userPlaceTypeRepository: userPlaceTypeRepository,
            entitlementsService: entitlementsService,
            clock: { Self.now }
        )
    }

    private func makeFreeVMAtCustomDrinkLimit() async -> AddRecordViewModel {
        let vm = makeFreeVM()
        // Optimistic insert leaves the in-memory array in sync after
        // each await — no observation pump needed.
        _ = await vm.addCustomDrinkType(name: "A", emoji: "☕")
        _ = await vm.addCustomDrinkType(name: "B", emoji: "🍵")
        _ = await vm.addCustomDrinkType(name: "C", emoji: "🧋")
        precondition(vm.customDrinkTypes.count == 3, "Setup failed")
        return vm
    }

    private func makeFreeVMAtCustomSizeLimit() async -> AddRecordViewModel {
        let vm = makeFreeVM()
        // Volumes outside the bundled catalog so the smart dedup
        // doesn't transparently re-route to a system size.
        _ = await vm.addCustomDrinkSize(volumeML: 333)
        _ = await vm.addCustomDrinkSize(volumeML: 444)
        _ = await vm.addCustomDrinkSize(volumeML: 555)
        precondition(vm.customDrinkSizes.count == 3, "Setup failed")
        return vm
    }

    private func makeFreeVMAtCustomPlaceLimit() async -> AddRecordViewModel {
        let vm = makeFreeVM()
        _ = await vm.addCustomPlaceType(name: "Home", emoji: "🏠")
        _ = await vm.addCustomPlaceType(name: "Office", emoji: "🏢")
        _ = await vm.addCustomPlaceType(name: "Park", emoji: "🌳")
        precondition(vm.customPlaceTypes.count == 3, "Setup failed")
        return vm
    }
}

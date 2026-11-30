import XCTest
@testable import Coffee

/// Tests for `MyCatalogsViewModel` add-flow extensions (C77 polish v1).
///
/// We deliberately scope to the **new** behaviour added in polish v1
/// (add methods + paywall gating + size dedup) since the pre-existing
/// `delete*` and `update*` paths are exercised through the in-memory
/// repository tests already (`InMemoryUserDrinkTypeRepositoryTests` etc).
@MainActor
final class MyCatalogsViewModelTests: XCTestCase {

    // MARK: - Helpers

    private func makeViewModel(
        entitlements: any EntitlementsService = FreeEntitlementsService(),
        appCatalogs: AppCatalogs = AppCatalogs.preview,
        clock: @escaping () -> Date = { Date(timeIntervalSince1970: 1_000) }
    ) -> (
        MyCatalogsViewModel,
        InMemoryUserDrinkTypeRepository,
        InMemoryUserDrinkSizeRepository,
        InMemoryUserPlaceTypeRepository
    ) {
        let drinkTypes = InMemoryUserDrinkTypeRepository()
        let drinkSizes = InMemoryUserDrinkSizeRepository()
        let placeTypes = InMemoryUserPlaceTypeRepository()
        let vm = MyCatalogsViewModel(
            userID: "test-user",
            drinkTypeRepository: drinkTypes,
            drinkSizeRepository: drinkSizes,
            placeTypeRepository: placeTypes,
            appCatalogs: appCatalogs,
            entitlementsService: entitlements,
            clock: clock
        )
        return (vm, drinkTypes, drinkSizes, placeTypes)
    }

    // MARK: - addDrinkType

    func test_addDrinkType_validInput_persistsThroughRepository() async throws {
        let (vm, drinkTypes, _, _) = makeViewModel()

        let didCommit = await vm.addDrinkType(name: "Matcha", emoji: "🍵")

        XCTAssertTrue(didCommit)
        XCTAssertNil(vm.error)
        XCTAssertNil(vm.paywallBlock)
        let stored = try await drinkTypes.snapshot(userID: "test-user")
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.name, "Matcha")
        XCTAssertEqual(stored.first?.emoji, "🍵")
    }

    func test_addDrinkType_invalidInput_setsValidationError() async {
        let (vm, _, _, _) = makeViewModel()

        let didCommit = await vm.addDrinkType(name: "", emoji: "🍵")

        XCTAssertFalse(didCommit)
        XCTAssertEqual(vm.error, .validation)
    }

    func test_addDrinkType_atFreeCap_blocksWithPaywall() async {
        let entitlements = FreeEntitlementsService()
        let (vm, drinkTypes, _, _) = makeViewModel(entitlements: entitlements)
        // Seed cap=3 existing customs so the next add hits the gate.
        for index in 0 ..< FreeEntitlementsService.customEntityLimit {
            try? await drinkTypes.add(
                UserDrinkType(
                    id: UUID(),
                    name: "Drink \(index)",
                    emoji: "☕",
                    createdAt: Date(timeIntervalSince1970: TimeInterval(index))
                ),
                userID: "test-user"
            )
        }
        // Reflect the seeded state into the VM's local snapshot —
        // the VM gates on `drinkTypes.count`, not the live stream.
        let task = Task { await vm.start() }
        // Yield until we observe 3 — `start()` runs forever, so cancel.
        for _ in 0 ..< 20 {
            await Task.yield()
            if vm.drinkTypes.count == FreeEntitlementsService.customEntityLimit { break }
        }
        task.cancel()

        let didCommit = await vm.addDrinkType(name: "Latte", emoji: "🥛")

        XCTAssertFalse(didCommit)
        XCTAssertNotNil(vm.paywallBlock)
        if case .customLimitReached(let kind, let limit, let current) = vm.paywallBlock {
            XCTAssertEqual(kind, .drinkType)
            XCTAssertEqual(limit, FreeEntitlementsService.customEntityLimit)
            XCTAssertEqual(current, FreeEntitlementsService.customEntityLimit)
        } else {
            XCTFail("expected customLimitReached, got \(String(describing: vm.paywallBlock))")
        }
    }

    func test_requestAdd_launchAtCap_doesNotRaisePaywall() async {
        let (vm, _, _, _) = makeViewModel(entitlements: LaunchEntitlementsService())
        let cap = CustomEntityKind.drinkType.protectiveCap
        for i in 0 ..< cap {
            _ = await vm.addDrinkType(name: "Drink \(i)", emoji: "☕")
        }
        XCTAssertFalse(vm.canAddCustomEntity(.drinkType))
        XCTAssertFalse(vm.offersUpgrade)

        XCTAssertFalse(vm.requestPresentAddCustomSheet(.drinkType))
        let didCommit = await vm.addDrinkType(name: "One more", emoji: "☕")
        XCTAssertFalse(didCommit)
        XCTAssertNil(vm.paywallBlock)
    }

    func test_addDrinkType_premiumUnlimited_neverBlocks() async {
        let entitlements = PremiumEntitlementsService()
        let (vm, _, _, _) = makeViewModel(entitlements: entitlements)

        for i in 0 ..< 7 {
            let didCommit = await vm.addDrinkType(name: "Drink \(i)", emoji: "☕")
            XCTAssertTrue(didCommit, "Premium should never gate at any count, failed at \(i)")
        }
        XCTAssertNil(vm.paywallBlock)
    }

    // MARK: - addDrinkSize (dedup)

    func test_addDrinkSize_systemDuplicate_raisesHintWithoutWriting() async throws {
        // 350ml is in the bundled catalog (CatalogServiceMock.preview).
        let (vm, _, drinkSizes, _) = makeViewModel()

        let didCommit = await vm.addDrinkSize(volumeML: 350)

        XCTAssertTrue(didCommit, "dedup-system is a 'you're done' outcome (sheet should dismiss)")
        if case .duplicateSystem(let volumeML) = vm.sizeAddHint {
            XCTAssertEqual(volumeML, 350)
        } else {
            XCTFail("expected duplicateSystem, got \(String(describing: vm.sizeAddHint))")
        }
        let stored = try await drinkSizes.snapshot(userID: "test-user")
        XCTAssertTrue(stored.isEmpty, "no write should occur on system-dup")
    }

    func test_addDrinkSize_customDuplicate_raisesHintWithoutDoubleWrite() async throws {
        let (vm, _, drinkSizes, _) = makeViewModel()
        try await drinkSizes.add(
            UserDrinkSize(id: UUID(), volumeML: 333, createdAt: Date(timeIntervalSince1970: 1)),
            userID: "test-user"
        )
        // Sync VM local state.
        let task = Task { await vm.start() }
        for _ in 0 ..< 20 {
            await Task.yield()
            if vm.drinkSizes.count == 1 { break }
        }
        task.cancel()

        let didCommit = await vm.addDrinkSize(volumeML: 333)

        XCTAssertTrue(didCommit)
        if case .duplicateCustom(let volumeML) = vm.sizeAddHint {
            XCTAssertEqual(volumeML, 333)
        } else {
            XCTFail("expected duplicateCustom, got \(String(describing: vm.sizeAddHint))")
        }
        let stored = try await drinkSizes.snapshot(userID: "test-user")
        XCTAssertEqual(stored.count, 1, "no double-write on custom-dup")
    }

    func test_addDrinkSize_brandNewVolume_persistsThroughRepository() async throws {
        let (vm, _, drinkSizes, _) = makeViewModel()

        let didCommit = await vm.addDrinkSize(volumeML: 333)

        XCTAssertTrue(didCommit)
        XCTAssertNil(vm.sizeAddHint)
        let stored = try await drinkSizes.snapshot(userID: "test-user")
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.volumeML, 333)
    }

    func test_addDrinkSize_invalidVolume_setsValidationError() async {
        let (vm, _, _, _) = makeViewModel()

        let didCommit = await vm.addDrinkSize(volumeML: 9_999) // > maxVolumeML

        XCTAssertFalse(didCommit)
        XCTAssertEqual(vm.error, .validation)
    }

    // MARK: - addPlaceType

    func test_addPlaceType_validInput_persistsThroughRepository() async throws {
        let (vm, _, _, placeTypes) = makeViewModel()

        let didCommit = await vm.addPlaceType(name: "Bookshop café", emoji: "📚")

        XCTAssertTrue(didCommit)
        let stored = try await placeTypes.snapshot(userID: "test-user")
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.name, "Bookshop café")
    }

    // MARK: - paywallBlock plumbing

    func test_requestPresentAddCustomSheet_atCap_setsPaywallBlock() async {
        let (vm, drinkTypes, _, _) = makeViewModel(entitlements: FreeEntitlementsService())
        for index in 0 ..< FreeEntitlementsService.customEntityLimit {
            try? await drinkTypes.add(
                UserDrinkType(
                    id: UUID(),
                    name: "Drink \(index)",
                    emoji: "☕",
                    createdAt: Date(timeIntervalSince1970: TimeInterval(index))
                ),
                userID: "test-user"
            )
        }
        let task = Task { await vm.start() }
        for _ in 0 ..< 20 {
            await Task.yield()
            if vm.drinkTypes.count == FreeEntitlementsService.customEntityLimit { break }
        }
        task.cancel()

        let didProceed = vm.requestPresentAddCustomSheet(.drinkType)

        XCTAssertFalse(didProceed)
        XCTAssertNotNil(vm.paywallBlock)
    }

    func test_requestPresentAddCustomSheet_underCap_returnsTrue() async {
        let (vm, _, _, _) = makeViewModel(entitlements: FreeEntitlementsService())

        let didProceed = vm.requestPresentAddCustomSheet(.drinkType)

        XCTAssertTrue(didProceed)
        XCTAssertNil(vm.paywallBlock)
    }

    func test_dismissPaywall_clearsBlock() {
        let (vm, _, _, _) = makeViewModel()
        vm.paywallBlock = .customLimitReached(kind: .drinkType, limit: 3, current: 3)

        vm.dismissPaywall()

        XCTAssertNil(vm.paywallBlock)
    }

    func test_dismissSizeAddHint_clearsHint() {
        let (vm, _, _, _) = makeViewModel()
        vm.sizeAddHint = .duplicateCustom(volumeML: 333)

        vm.dismissSizeAddHint()

        XCTAssertNil(vm.sizeAddHint)
    }
}

// MARK: - Snapshot helper for in-memory repositories

private extension InMemoryUserDrinkTypeRepository {
    /// One-shot read helper for tests — pulls the first emit off
    /// `observe(userID:)` and cancels.
    func snapshot(userID: String) async throws -> [UserDrinkType] {
        for await batch in observe(userID: userID) {
            return batch
        }
        return []
    }
}

private extension InMemoryUserDrinkSizeRepository {
    func snapshot(userID: String) async throws -> [UserDrinkSize] {
        for await batch in observe(userID: userID) {
            return batch
        }
        return []
    }
}

private extension InMemoryUserPlaceTypeRepository {
    func snapshot(userID: String) async throws -> [UserPlaceType] {
        for await batch in observe(userID: userID) {
            return batch
        }
        return []
    }
}

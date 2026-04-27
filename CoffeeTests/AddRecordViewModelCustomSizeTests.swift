import XCTest
@testable import Coffee

@MainActor
final class AddRecordViewModelCustomSizeTests: XCTestCase {

    private static let userID = "u1"
    private static let now: Date = Date(timeIntervalSince1970: 1_777_550_400)

    private func makeVM(
        userDrinkSizeRepository: UserDrinkSizeRepository = InMemoryUserDrinkSizeRepository()
    ) -> AddRecordViewModel {
        AddRecordViewModel(
            userID: Self.userID,
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            userDrinkSizeRepository: userDrinkSizeRepository,
            clock: { Self.now }
        )
    }

    // MARK: - drinkSizeChoices

    func test_drinkSizeChoices_includesAllSystemSizesByDefault() {
        let vm = makeVM()
        let systemIDs = AppCatalogs.preview.drinkSizes.map(\.id)
        let choiceSystemIDs = vm.drinkSizeChoices.compactMap { choice -> String? in
            if case .system(let size) = choice { return size.id }
            return nil
        }
        XCTAssertEqual(choiceSystemIDs, systemIDs)
    }

    func test_drinkSizeChoices_putsCustomSizesFirst() async {
        let repo = InMemoryUserDrinkSizeRepository()
        let vm = makeVM(userDrinkSizeRepository: repo)

        let custom = UserDrinkSize(id: UUID(), volumeML: 333, createdAt: Self.now)
        try? await repo.add(custom, userID: Self.userID)

        let observerTask = Task { await vm.start() }
        await waitUntil("custom appears in vm") { vm.customDrinkSizes.count == 1 }
        observerTask.cancel()

        guard case .custom(let first) = vm.drinkSizeChoices.first else {
            return XCTFail("Custom sizes must precede system catalogue")
        }
        XCTAssertEqual(first, custom)
    }

    // MARK: - addCustomDrinkSize: validation

    func test_addCustomDrinkSize_rejectsZero() async {
        let vm = makeVM()
        let ok = await vm.addCustomDrinkSize(volumeML: 0)
        XCTAssertFalse(ok)
        XCTAssertEqual(
            vm.customDrinkSizeError,
            .volumeOutOfRange(min: UserDrinkSize.minVolumeML, max: UserDrinkSize.maxVolumeML)
        )
        XCTAssertNil(vm.draft.drinkSizeID)
    }

    func test_addCustomDrinkSize_rejectsAboveMax() async {
        let vm = makeVM()
        let ok = await vm.addCustomDrinkSize(volumeML: UserDrinkSize.maxVolumeML + 1)
        XCTAssertFalse(ok)
        XCTAssertEqual(
            vm.customDrinkSizeError,
            .volumeOutOfRange(min: UserDrinkSize.minVolumeML, max: UserDrinkSize.maxVolumeML)
        )
    }

    // MARK: - addCustomDrinkSize: happy path + dedup

    func test_addCustomDrinkSize_persistsAndAutoSelectsWhenNew() async {
        let repo = InMemoryUserDrinkSizeRepository()
        let vm = makeVM(userDrinkSizeRepository: repo)

        // 333 ml is not in the bundled catalog (catalog has typical
        // round-number buckets like 100/150/200/250/300/350/400),
        // so this should create a real custom record.
        let ok = await vm.addCustomDrinkSize(volumeML: 333)

        XCTAssertTrue(ok)
        XCTAssertNil(vm.customDrinkSizeError)
        guard let id = vm.draft.drinkSizeID, UUID(uuidString: id) != nil else {
            return XCTFail("Expected a UUID-shaped custom-size selection, got \(String(describing: vm.draft.drinkSizeID))")
        }
    }

    func test_addCustomDrinkSize_dedupsAgainstSystemCatalog() async {
        let repo = InMemoryUserDrinkSizeRepository()
        let vm = makeVM(userDrinkSizeRepository: repo)

        // Pick a known system size from the preview catalog so the
        // assertion stays robust if catalog values change.
        guard let systemSize = AppCatalogs.preview.drinkSizes.first else {
            return XCTFail("Preview catalog has no system sizes")
        }

        let ok = await vm.addCustomDrinkSize(volumeML: systemSize.volumeML)

        XCTAssertTrue(ok)
        XCTAssertEqual(vm.customDrinkSizeError, .duplicateSystem(volumeML: systemSize.volumeML))
        // Form points at the system size's id, NOT a UUID.
        XCTAssertEqual(vm.draft.drinkSizeID, systemSize.id)
        // No custom record should have been written.
        let observed = await firstEmission(repo.observe(userID: Self.userID))
        XCTAssertEqual(observed ?? [], [])
    }

    func test_addCustomDrinkSize_dedupsAgainstExistingCustom() async {
        let repo = InMemoryUserDrinkSizeRepository()
        let existing = UserDrinkSize(id: UUID(), volumeML: 333, createdAt: Self.now.addingTimeInterval(-100))
        try? await repo.add(existing, userID: Self.userID)

        let vm = makeVM(userDrinkSizeRepository: repo)
        let observerTask = Task { await vm.start() }
        await waitUntil("seed observed") { vm.customDrinkSizes.count == 1 }

        let ok = await vm.addCustomDrinkSize(volumeML: 333)

        XCTAssertTrue(ok)
        XCTAssertEqual(vm.customDrinkSizeError, .duplicateCustom(volumeML: 333))
        XCTAssertEqual(vm.draft.drinkSizeID, existing.id.uuidString)
        // Storage still holds exactly one entry — no clone.
        XCTAssertEqual(vm.customDrinkSizes.count, 1)
        observerTask.cancel()
    }

    // MARK: - addCustomDrinkSize: repository errors

    func test_addCustomDrinkSize_translatesPermissionDenied() async {
        let throwing = ThrowingUserDrinkSizeRepository(error: .permissionDenied)
        let vm = makeVM(userDrinkSizeRepository: throwing)

        let ok = await vm.addCustomDrinkSize(volumeML: 333)

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customDrinkSizeError, .permissionDenied)
    }

    func test_addCustomDrinkSize_translatesOffline() async {
        let throwing = ThrowingUserDrinkSizeRepository(error: .offline)
        let vm = makeVM(userDrinkSizeRepository: throwing)

        let ok = await vm.addCustomDrinkSize(volumeML: 333)

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customDrinkSizeError, .offline)
    }

    // MARK: - deleteCustomDrinkSize

    func test_deleteCustomDrinkSize_clearsDraftSelectionWhenOrphaning() async {
        let repo = InMemoryUserDrinkSizeRepository()
        let vm = makeVM(userDrinkSizeRepository: repo)

        _ = await vm.addCustomDrinkSize(volumeML: 333)
        guard let id = vm.draft.drinkSizeID, let uuid = UUID(uuidString: id) else {
            return XCTFail("Add did not auto-select the new custom size")
        }

        await vm.deleteCustomDrinkSize(id: uuid)

        XCTAssertNil(vm.draft.drinkSizeID)
    }

    func test_deleteCustomDrinkSize_keepsSelectionWhenUnrelated() async {
        let repo = InMemoryUserDrinkSizeRepository()
        let vm = makeVM(userDrinkSizeRepository: repo)

        _ = await vm.addCustomDrinkSize(volumeML: 333)
        // Switch to a known system size before deleting the
        // unrelated custom one.
        guard let systemID = AppCatalogs.preview.drinkSizes.first?.id else {
            return XCTFail("Preview catalog has no system sizes")
        }
        vm.setDrinkSize(id: systemID)

        let unrelated = UUID()
        try? await repo.add(
            UserDrinkSize(id: unrelated, volumeML: 444, createdAt: Self.now),
            userID: Self.userID
        )

        await vm.deleteCustomDrinkSize(id: unrelated)

        XCTAssertEqual(vm.draft.drinkSizeID, systemID)
    }

    // MARK: - dismissCustomDrinkSizeError

    func test_dismissCustomDrinkSizeError_clearsState() async {
        let vm = makeVM()
        _ = await vm.addCustomDrinkSize(volumeML: 0)
        XCTAssertNotNil(vm.customDrinkSizeError)

        vm.dismissCustomDrinkSizeError()

        XCTAssertNil(vm.customDrinkSizeError)
    }

    // MARK: - selectedDrinkSizeChoice

    func test_selectedDrinkSizeChoice_returnsNilForOrphan() {
        let vm = makeVM()
        vm.setDrinkSize(id: UUID().uuidString)
        XCTAssertNil(vm.selectedDrinkSizeChoice)
    }

    func test_selectedDrinkSizeChoice_resolvesSystemSize() {
        let vm = makeVM()
        guard let systemID = AppCatalogs.preview.drinkSizes.first?.id else {
            return XCTFail("Preview catalog has no system sizes")
        }
        vm.setDrinkSize(id: systemID)
        guard case .system(let size) = vm.selectedDrinkSizeChoice else {
            return XCTFail("Expected .system, got \(String(describing: vm.selectedDrinkSizeChoice))")
        }
        XCTAssertEqual(size.id, systemID)
    }

    // MARK: - Helpers

    private func waitUntil(
        _ message: String,
        timeoutMS: UInt64 = 1_000,
        condition: @escaping @MainActor () -> Bool
    ) async {
        let pollNS: UInt64 = 5_000_000  // 5ms
        var elapsedNS: UInt64 = 0
        while !condition() {
            try? await Task.sleep(nanoseconds: pollNS)
            elapsedNS += pollNS
            if elapsedNS > timeoutMS * 1_000_000 {
                return XCTFail("Timed out waiting for: \(message)")
            }
        }
    }

    private func firstEmission(_ stream: AsyncStream<[UserDrinkSize]>) async -> [UserDrinkSize]? {
        var iterator = stream.makeAsyncIterator()
        return await iterator.next()
    }
}

// MARK: - ThrowingUserDrinkSizeRepository

private final class ThrowingUserDrinkSizeRepository: UserDrinkSizeRepository, @unchecked Sendable {
    private let error: UserDrinkSizeRepositoryError

    init(error: UserDrinkSizeRepositoryError) {
        self.error = error
    }

    func observe(userID: String) -> AsyncStream<[UserDrinkSize]> {
        AsyncStream { continuation in
            continuation.yield([])
        }
    }

    func add(_ size: UserDrinkSize, userID: String) async throws {
        throw error
    }

    func delete(id: UUID, userID: String) async throws {
        throw error
    }
}

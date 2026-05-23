import XCTest
@testable import Coffee

@MainActor
final class AddRecordViewModelCustomPlaceTests: XCTestCase {

    private static let userID = "u1"
    private static let now: Date = Date(timeIntervalSince1970: 1_777_550_400)

    private func makeVM(
        userPlaceTypeRepository: UserPlaceTypeRepository = InMemoryUserPlaceTypeRepository()
    ) -> AddRecordViewModel {
        AddRecordViewModel(
            userID: Self.userID,
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            userDrinkTypeRepository: InMemoryUserDrinkTypeRepository(),
            userDrinkSizeRepository: InMemoryUserDrinkSizeRepository(),
            userPlaceTypeRepository: userPlaceTypeRepository,
            clock: { Self.now }
        )
    }

    // MARK: - placeTypeChoices

    func test_placeTypeChoices_includesAllSystemTypesByDefault() {
        let vm = makeVM()
        let systemIDs = AppCatalogs.preview.placeTypes.map(\.id)
        let choiceSystemIDs = vm.placeTypeChoices.compactMap { choice -> String? in
            if case .system(let type) = choice { return type.id }
            return nil
        }
        XCTAssertEqual(choiceSystemIDs, systemIDs)
    }

    func test_placeTypeChoices_putsCustomPlacesFirst() async {
        let repo = InMemoryUserPlaceTypeRepository()
        let vm = makeVM(userPlaceTypeRepository: repo)

        let custom = UserPlaceType(
            id: UUID(),
            name: "Beach kiosk",
            emoji: "🏖️",
            createdAt: Self.now
        )
        try? await repo.add(custom, userID: Self.userID)

        // Pump the observation loop until the VM has picked up the
        // custom place — the picker only surfaces it correctly once
        // the AsyncStream has yielded.
        let observerTask = Task { await vm.start() }
        await waitUntil("custom place appears in vm") { vm.customPlaceTypes.count == 1 }
        observerTask.cancel()

        guard case .custom(let first) = vm.placeTypeChoices.first else {
            return XCTFail("Custom places must precede system catalogue")
        }
        XCTAssertEqual(first, custom)
    }

    // MARK: - addCustomPlaceType

    func test_addCustomPlaceType_validatesAndPersists() async {
        let repo = InMemoryUserPlaceTypeRepository()
        let vm = makeVM(userPlaceTypeRepository: repo)

        let ok = await vm.addCustomPlaceType(name: "Beach kiosk", emoji: "🏖️")

        XCTAssertTrue(ok)
        XCTAssertNil(vm.customPlaceTypeError)
        // Auto-selection so the user sees their place chosen.
        XCTAssertNotNil(vm.draft.placeTypeID)
    }

    func test_addCustomPlaceType_surfacesValidationErrorAndDoesNotSelect() async {
        let vm = makeVM()
        let ok = await vm.addCustomPlaceType(name: "", emoji: "🏠")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customPlaceTypeError, .nameEmpty)
        XCTAssertNil(vm.draft.placeTypeID)
    }

    func test_addCustomPlaceType_surfacesEmojiInvalidForAsciiLetter() async {
        let vm = makeVM()
        let ok = await vm.addCustomPlaceType(name: "Office", emoji: "O")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customPlaceTypeError, .emojiInvalid)
    }

    func test_addCustomPlaceType_doesNotDeduplicateOnName() async {
        let repo = InMemoryUserPlaceTypeRepository()
        let vm = makeVM(userPlaceTypeRepository: repo)

        // Identical name + emoji is permitted by design — we don't
        // dedup places. The test pins that contract so a future
        // accidental dedup helper trips this case.
        _ = await vm.addCustomPlaceType(name: "Home", emoji: "🏠")
        let ok = await vm.addCustomPlaceType(name: "Home", emoji: "🏠")

        XCTAssertTrue(ok)
        XCTAssertNil(vm.customPlaceTypeError)
    }

    func test_addCustomPlaceType_translatesPermissionDenied() async {
        let throwing = ThrowingUserPlaceTypeRepository(error: .permissionDenied)
        let vm = makeVM(userPlaceTypeRepository: throwing)

        let ok = await vm.addCustomPlaceType(name: "Home", emoji: "🏠")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customPlaceTypeError, .permissionDenied)
    }

    func test_addCustomPlaceType_translatesOffline() async {
        let throwing = ThrowingUserPlaceTypeRepository(error: .offline)
        let vm = makeVM(userPlaceTypeRepository: throwing)

        let ok = await vm.addCustomPlaceType(name: "Home", emoji: "🏠")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customPlaceTypeError, .offline)
    }

    // MARK: - deleteCustomPlaceType

    func test_deleteCustomPlaceType_clearsDraftSelectionWhenOrphaning() async {
        let repo = InMemoryUserPlaceTypeRepository()
        let vm = makeVM(userPlaceTypeRepository: repo)

        _ = await vm.addCustomPlaceType(name: "Home", emoji: "🏠")
        guard let id = vm.draft.placeTypeID,
              let uuid = UUID(uuidString: id) else {
            return XCTFail("Add did not auto-select the new place type")
        }

        await vm.deleteCustomPlaceType(id: uuid)

        XCTAssertNil(vm.draft.placeTypeID)
    }

    func test_deleteCustomPlaceType_keepsSelectionWhenUnrelated() async {
        let repo = InMemoryUserPlaceTypeRepository()
        let vm = makeVM(userPlaceTypeRepository: repo)

        _ = await vm.addCustomPlaceType(name: "Home", emoji: "🏠")
        // Switch to a system place before deleting an unrelated
        // custom one — we want to assert the selection survives.
        vm.selectPlaceType(.system(AppCatalogs.preview.placeType(id: "cafe")!))

        let unrelated = UUID()
        try? await repo.add(
            UserPlaceType(id: unrelated, name: "Office", emoji: "🏢", createdAt: Self.now),
            userID: Self.userID
        )

        await vm.deleteCustomPlaceType(id: unrelated)

        XCTAssertEqual(vm.draft.placeTypeID, "cafe")
    }

    // MARK: - dismissCustomPlaceTypeError

    func test_dismissCustomPlaceTypeError_clearsState() async {
        let vm = makeVM()
        _ = await vm.addCustomPlaceType(name: "", emoji: "🏠")
        XCTAssertNotNil(vm.customPlaceTypeError)

        vm.dismissCustomPlaceTypeError()

        XCTAssertNil(vm.customPlaceTypeError)
    }

    // MARK: - selectedPlaceTypeChoice

    func test_selectedPlaceTypeChoice_returnsNilForOrphan() {
        let vm = makeVM()
        vm.draft.placeTypeID = UUID().uuidString
        XCTAssertNil(vm.selectedPlaceTypeChoice)
    }

    func test_selectedPlaceTypeChoice_returnsSystemForCatalogID() {
        let vm = makeVM()
        vm.selectPlaceType(.system(AppCatalogs.preview.placeType(id: "office")!))
        guard case .system(let type) = vm.selectedPlaceTypeChoice else {
            return XCTFail("Expected .system, got \(String(describing: vm.selectedPlaceTypeChoice))")
        }
        XCTAssertEqual(type.id, "office")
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
}

// MARK: - ThrowingUserPlaceTypeRepository

/// Test double that lets us assert how the VM translates each
/// repository error into its user-visible counterpart. Local to
/// this file so concurrent test runs across other suites can't
/// share state.
private final class ThrowingUserPlaceTypeRepository: UserPlaceTypeRepository, @unchecked Sendable {
    private let error: UserPlaceTypeRepositoryError

    init(error: UserPlaceTypeRepositoryError) {
        self.error = error
    }

    func observe(userID: String) -> AsyncStream<[UserPlaceType]> {
        AsyncStream { continuation in
            continuation.yield([])
        }
    }

    func add(_ type: UserPlaceType, userID: String) async throws {
        throw error
    }

    func update(_ type: UserPlaceType, userID: String) async throws {
        throw error
    }

    func delete(id: UUID, userID: String) async throws {
        throw error
    }
}

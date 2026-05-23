import XCTest
@testable import Coffee

@MainActor
final class AddRecordViewModelCustomDrinkTests: XCTestCase {

    private static let userID = "u1"
    private static let now: Date = Date(timeIntervalSince1970: 1_777_550_400)

    private func makeVM(
        userDrinkTypeRepository: UserDrinkTypeRepository = InMemoryUserDrinkTypeRepository()
    ) -> AddRecordViewModel {
        AddRecordViewModel(
            userID: Self.userID,
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            userDrinkTypeRepository: userDrinkTypeRepository,
            clock: { Self.now }
        )
    }

    // MARK: - drinkTypeChoices

    func test_drinkTypeChoices_includesAllSystemTypesByDefault() {
        let vm = makeVM()
        let systemIDs = AppCatalogs.preview.drinkTypes.map(\.id)
        let choiceSystemIDs = vm.drinkTypeChoices.compactMap { choice -> String? in
            if case .system(let type) = choice { return type.id }
            return nil
        }
        XCTAssertEqual(choiceSystemIDs, systemIDs)
    }

    func test_drinkTypeChoices_putsCustomDrinksFirst() async {
        let repo = InMemoryUserDrinkTypeRepository()
        let vm = makeVM(userDrinkTypeRepository: repo)

        let custom = UserDrinkType(
            id: UUID(),
            name: "Matcha Latte",
            emoji: "🍵",
            createdAt: Self.now
        )
        try? await repo.add(custom, userID: Self.userID)

        // Pump the observation loop so `customDrinkTypes` is populated.
        let observerTask = Task { await vm.start() }
        await waitUntil("custom appears in vm") { vm.customDrinkTypes.count == 1 }
        observerTask.cancel()

        guard case .custom(let first) = vm.drinkTypeChoices.first else {
            return XCTFail("Custom drinks must precede system catalogue")
        }
        XCTAssertEqual(first, custom)
    }

    // MARK: - addCustomDrinkType

    func test_addCustomDrinkType_validatesAndPersists() async {
        let repo = InMemoryUserDrinkTypeRepository()
        let vm = makeVM(userDrinkTypeRepository: repo)

        let ok = await vm.addCustomDrinkType(name: "Matcha Latte", emoji: "🍵")

        XCTAssertTrue(ok)
        XCTAssertNil(vm.customDrinkTypeError)
        // Selection auto-applies so the user sees their drink chosen.
        XCTAssertNotNil(vm.draft.drinkTypeID)
    }

    func test_addCustomDrinkType_surfacesValidationErrorAndDoesNotSelect() async {
        let vm = makeVM()
        let ok = await vm.addCustomDrinkType(name: "", emoji: "🍵")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customDrinkTypeError, .nameEmpty)
        XCTAssertNil(vm.draft.drinkTypeID)
    }

    func test_addCustomDrinkType_surfacesEmojiInvalidForAsciiLetter() async {
        let vm = makeVM()
        let ok = await vm.addCustomDrinkType(name: "Espresso", emoji: "E")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customDrinkTypeError, .emojiInvalid)
    }

    func test_addCustomDrinkType_translatesPermissionDenied() async {
        let throwing = ThrowingUserDrinkTypeRepository(error: .permissionDenied)
        let vm = makeVM(userDrinkTypeRepository: throwing)

        let ok = await vm.addCustomDrinkType(name: "Matcha", emoji: "🍵")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customDrinkTypeError, .permissionDenied)
    }

    func test_addCustomDrinkType_translatesOffline() async {
        let throwing = ThrowingUserDrinkTypeRepository(error: .offline)
        let vm = makeVM(userDrinkTypeRepository: throwing)

        let ok = await vm.addCustomDrinkType(name: "Matcha", emoji: "🍵")

        XCTAssertFalse(ok)
        XCTAssertEqual(vm.customDrinkTypeError, .offline)
    }

    // MARK: - deleteCustomDrinkType

    func test_deleteCustomDrinkType_clearsDraftSelectionWhenOrphaning() async {
        let repo = InMemoryUserDrinkTypeRepository()
        let vm = makeVM(userDrinkTypeRepository: repo)

        _ = await vm.addCustomDrinkType(name: "Matcha", emoji: "🍵")
        guard let id = vm.draft.drinkTypeID,
              let uuid = UUID(uuidString: id) else {
            return XCTFail("Add did not auto-select the new drink type")
        }

        await vm.deleteCustomDrinkType(id: uuid)

        XCTAssertNil(vm.draft.drinkTypeID)
    }

    func test_deleteCustomDrinkType_keepsSelectionWhenUnrelated() async {
        let repo = InMemoryUserDrinkTypeRepository()
        let vm = makeVM(userDrinkTypeRepository: repo)

        _ = await vm.addCustomDrinkType(name: "Matcha", emoji: "🍵")
        // Switch the form to a system type before deleting the
        // unrelated custom one.
        vm.setDrinkType(id: "espresso")

        let unrelated = UUID()
        try? await repo.add(
            UserDrinkType(id: unrelated, name: "Mocha", emoji: "🍫", createdAt: Self.now),
            userID: Self.userID
        )

        await vm.deleteCustomDrinkType(id: unrelated)

        XCTAssertEqual(vm.draft.drinkTypeID, "espresso")
    }

    // MARK: - dismissCustomDrinkTypeError

    func test_dismissCustomDrinkTypeError_clearsState() async {
        let vm = makeVM()
        _ = await vm.addCustomDrinkType(name: "", emoji: "🍵")
        XCTAssertNotNil(vm.customDrinkTypeError)

        vm.dismissCustomDrinkTypeError()

        XCTAssertNil(vm.customDrinkTypeError)
    }

    // MARK: - selectedDrinkTypeChoice

    func test_selectedDrinkTypeChoice_returnsNilForOrphan() {
        let vm = makeVM()
        vm.setDrinkType(id: UUID().uuidString)
        XCTAssertNil(vm.selectedDrinkTypeChoice)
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

// MARK: - ThrowingUserDrinkTypeRepository

private final class ThrowingUserDrinkTypeRepository: UserDrinkTypeRepository, @unchecked Sendable {
    private let error: UserDrinkTypeRepositoryError

    init(error: UserDrinkTypeRepositoryError) {
        self.error = error
    }

    func observe(userID: String) -> AsyncStream<[UserDrinkType]> {
        AsyncStream { continuation in
            continuation.yield([])
        }
    }

    func add(_ type: UserDrinkType, userID: String) async throws {
        throw error
    }

    func update(_ type: UserDrinkType, userID: String) async throws {
        throw error
    }

    func delete(id: UUID, userID: String) async throws {
        throw error
    }
}

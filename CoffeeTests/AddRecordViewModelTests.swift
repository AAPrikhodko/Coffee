import XCTest
@testable import Coffee

@MainActor
final class AddRecordViewModelTests: XCTestCase {

    // MARK: - Helpers

    private static let now: Date = Date(timeIntervalSince1970: 1_777_550_400)

    private func makeContainer(
        repository: RecordRepository = RecordRepositoryMock()
    ) -> (vm: AddRecordViewModel, repo: RecordRepository) {
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: repository,
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            clock: { Self.now }
        )
        return (vm, repository)
    }

    private func fillValidDraft(_ vm: AddRecordViewModel) {
        vm.setDrinkType(id: "americano")
        vm.setDrinkSize(id: "ml250")
        vm.setPlaceType(id: "cafe")
        vm.draft.priceAmountText = "3.50"
        vm.draft.date = Self.now.addingTimeInterval(-3600)
        vm.setPlace(.fixture)
    }

    // MARK: - Init / seeding

    func test_init_seedsDefaultCurrency() {
        let (vm, _) = makeContainer()
        XCTAssertEqual(vm.draft.currencyCode, "USD")
    }

    func test_init_initialDraftCurrencyWinsOverDefault() {
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            initialDraft: AddRecordDraft(currencyCode: "EUR"),
            clock: { Self.now }
        )
        XCTAssertEqual(vm.draft.currencyCode, "EUR")
    }

    func test_init_invalidDefaultCurrencyFallsBackToUSD() {
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "ZZZZZZ",
            clock: { Self.now }
        )
        XCTAssertEqual(vm.draft.currencyCode, "USD")
    }

    // MARK: - Field setters

    func test_setDrinkType_storesID() {
        let (vm, _) = makeContainer()
        vm.setDrinkType(id: "espresso")
        XCTAssertEqual(vm.draft.drinkTypeID, "espresso")
        if case .system(let type) = vm.selectedDrinkTypeChoice {
            XCTAssertEqual(type.id, "espresso")
        } else {
            XCTFail("Expected .system DrinkTypeChoice for selected espresso")
        }
    }

    func test_setCurrency_uppercases() {
        let (vm, _) = makeContainer()
        vm.setCurrency(code: "rub")
        XCTAssertEqual(vm.draft.currencyCode, "RUB")
    }

    func test_setPlace_unblocksValidation() {
        let (vm, _) = makeContainer()
        fillValidDraft(vm)
        XCTAssertTrue(vm.canSubmit)
        // Clearing place via direct draft edit re-blocks.
        vm.draft.place = nil
        XCTAssertFalse(vm.canSubmit)
        // Setting it again unblocks.
        vm.setPlace(.fixture)
        XCTAssertTrue(vm.canSubmit)
    }

    // MARK: - canSubmit / invalidFields

    func test_canSubmit_falseWhenEmpty() {
        let (vm, _) = makeContainer()
        XCTAssertFalse(vm.canSubmit)
        XCTAssertFalse(vm.invalidFields.isEmpty)
    }

    func test_canSubmit_trueWhenAllFieldsValid() {
        let (vm, _) = makeContainer()
        fillValidDraft(vm)
        XCTAssertTrue(vm.canSubmit)
        XCTAssertTrue(vm.invalidFields.isEmpty)
    }

    func test_maxAllowedDate_tracksClock() {
        let (vm, _) = makeContainer()
        XCTAssertEqual(vm.maxAllowedDate, Self.now)
    }

    func test_minAllowedDate_defaultsToDistantPast() {
        let (vm, _) = makeContainer()
        XCTAssertEqual(vm.minAllowedDate, Calendar.current.startOfDay(for: .distantPast))
    }

    func test_minAllowedDate_isStartOfRegistrationDay() {
        let registeredAt = Self.now.addingTimeInterval(-3600 * 24 * 7) // 7 days ago
        let vm = AddRecordViewModel(
            userID: "u1",
            registeredAt: registeredAt,
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            clock: { Self.now }
        )
        XCTAssertEqual(vm.minAllowedDate, Calendar.current.startOfDay(for: registeredAt))
    }

    func test_canSubmit_falseWhenDateBeforeRegisteredAt() {
        // C100a.2: validation compares calendar days, so the boundary
        // is "strictly earlier day", not sub-day milliseconds.
        let registeredAt = Self.now.addingTimeInterval(-3 * 86_400) // 3 days ago
        let vm = AddRecordViewModel(
            userID: "u1",
            registeredAt: registeredAt,
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            clock: { Self.now }
        )
        fillValidDraft(vm)
        // fillValidDraft sets date to ~now — same day as `now`, valid.
        XCTAssertTrue(vm.canSubmit)
        // Push date 10 days before registeredAt → must invalidate.
        vm.draft.date = registeredAt.addingTimeInterval(-7 * 86_400)
        XCTAssertFalse(vm.canSubmit)
        XCTAssertTrue(vm.invalidFields.contains(.date))
    }

    func test_submit_rejectsDateBeforeRegisteredAt() async {
        // C100a.2: see day-level validation note above.
        let registeredAt = Self.now.addingTimeInterval(-3 * 86_400)
        let repo = RecordRepositoryMock(clock: { Self.now })
        let vm = AddRecordViewModel(
            userID: "u1",
            registeredAt: registeredAt,
            recordRepository: repo,
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            clock: { Self.now }
        )
        fillValidDraft(vm)
        vm.draft.date = registeredAt.addingTimeInterval(-7 * 86_400) // 10 days before sign-up
        await vm.submit()
        XCTAssertNil(vm.savedRecord)
        XCTAssertEqual(vm.topLevelError, .invalidDraft)
    }

    // MARK: - submit success

    func test_submit_persistsRecordAndInvokesCallback() async {
        let repo = RecordRepositoryMock(clock: { Self.now })
        var callbackRecord: Record?
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: repo,
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            onSubmitted: { callbackRecord = $0 },
            clock: { Self.now }
        )
        fillValidDraft(vm)

        await vm.submit()

        XCTAssertNotNil(vm.savedRecord)
        XCTAssertNil(vm.topLevelError)
        XCTAssertFalse(vm.isSubmitting)
        XCTAssertEqual(callbackRecord?.id, vm.savedRecord?.id)
        XCTAssertEqual(callbackRecord?.drinkTypeID, "americano")
        XCTAssertEqual(callbackRecord?.price.amount, Decimal(string: "3.50"))
    }

    func test_submit_persistsThroughRepository() async throws {
        let repo = RecordRepositoryMock(clock: { Self.now })
        let (vm, _) = makeContainer(repository: repo)
        fillValidDraft(vm)

        await vm.submit()

        guard let id = vm.savedRecord?.id else {
            return XCTFail("Expected a saved record id")
        }
        let fetched = try await repo.fetch(id: id)
        XCTAssertEqual(fetched.userID, "u1")
        XCTAssertEqual(fetched.drinkTypeID, "americano")
    }

    func test_submit_upsertsIntoRecentPlaces() async {
        let recentRepo = Location.InMemoryRecentPlacesRepository()
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(clock: { Self.now }),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            recentPlacesRepository: recentRepo,
            clock: { Self.now }
        )
        fillValidDraft(vm)

        await vm.submit()

        var iter = recentRepo.observe(userID: "u1").makeAsyncIterator()
        let snapshot = await iter.next()
        XCTAssertEqual(snapshot?.count, 1)
        XCTAssertEqual(snapshot?.first?.place.id, vm.savedRecord?.place.id)
    }

    func test_submit_succeedsEvenWhenRecentRepoFails() async {
        // Recents are a UX nicety — a failure there must not
        // poison the just-saved record.
        struct FailingRecents: Location.RecentPlacesRepository, @unchecked Sendable {
            func observe(userID: String) -> AsyncStream<[Location.RecentPlace]> {
                AsyncStream { _ in }
            }
            func upsert(_ place: Location.Place, userID: String, now: Date) async throws {
                throw Location.RecentPlacesRepositoryError.offline
            }
            func delete(id: UUID, userID: String) async throws {
                throw Location.RecentPlacesRepositoryError.offline
            }
        }
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(clock: { Self.now }),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            recentPlacesRepository: FailingRecents(),
            clock: { Self.now }
        )
        fillValidDraft(vm)

        await vm.submit()

        XCTAssertNotNil(vm.savedRecord)
        XCTAssertNil(vm.topLevelError)
    }

    // MARK: - submit failure paths

    func test_submit_setsInvalidDraftErrorWhenIncomplete() async {
        let (vm, _) = makeContainer()
        await vm.submit()
        XCTAssertEqual(vm.topLevelError, .invalidDraft)
        XCTAssertNil(vm.savedRecord)
    }

    func test_submit_translatesPermissionDenied() async {
        let throwing = ThrowingRecordRepository(error: .permissionDenied)
        let (vm, _) = makeContainer(repository: throwing)
        fillValidDraft(vm)

        await vm.submit()

        XCTAssertEqual(vm.topLevelError, .permissionDenied)
        XCTAssertNil(vm.savedRecord)
    }

    func test_submit_translatesOffline() async {
        let throwing = ThrowingRecordRepository(error: .offline)
        let (vm, _) = makeContainer(repository: throwing)
        fillValidDraft(vm)

        await vm.submit()

        XCTAssertEqual(vm.topLevelError, .offline)
    }

    func test_submit_translatesUnderlying() async {
        let underlying = NSError(domain: "test", code: 42)
        let throwing = ThrowingRecordRepository(error: .underlying(underlying))
        let (vm, _) = makeContainer(repository: throwing)
        fillValidDraft(vm)

        await vm.submit()

        guard case .underlying = vm.topLevelError else {
            return XCTFail("Expected underlying error, got \(String(describing: vm.topLevelError))")
        }
    }

    // MARK: - dismissTopLevelError

    func test_dismissTopLevelError_clearsState() async {
        let (vm, _) = makeContainer()
        await vm.submit()  // produces .invalidDraft
        XCTAssertEqual(vm.topLevelError, .invalidDraft)
        vm.dismissTopLevelError()
        XCTAssertNil(vm.topLevelError)
    }

    // MARK: - Optional details (rating + note)

    func test_submit_persistsRating() async {
        let repo = RecordRepositoryMock(clock: { Self.now })
        let (vm, _) = makeContainer(repository: repo)
        fillValidDraft(vm)
        vm.draft.rating = 4

        await vm.submit()

        XCTAssertEqual(vm.savedRecord?.rating, 4)
    }

    func test_submit_persistsTrimmedNotes() async {
        let repo = RecordRepositoryMock(clock: { Self.now })
        let (vm, _) = makeContainer(repository: repo)
        fillValidDraft(vm)
        vm.draft.notes = "   Best flat white in town!   "

        await vm.submit()

        XCTAssertEqual(vm.savedRecord?.notes, "Best flat white in town!")
    }

    func test_submit_dropsBlankNotes() async {
        let repo = RecordRepositoryMock(clock: { Self.now })
        let (vm, _) = makeContainer(repository: repo)
        fillValidDraft(vm)
        // Pure whitespace must not survive — we don't want the
        // record screen to show an empty bubble.
        vm.draft.notes = "   \n  "

        await vm.submit()

        XCTAssertNil(vm.savedRecord?.notes)
    }

    func test_submit_truncatesOverlongNotes() async {
        let repo = RecordRepositoryMock(clock: { Self.now })
        let (vm, _) = makeContainer(repository: repo)
        fillValidDraft(vm)
        let oversized = String(repeating: "a", count: AddRecordDraft.maxNotesLength + 100)
        vm.draft.notes = oversized

        await vm.submit()

        XCTAssertEqual(vm.savedRecord?.notes?.count, AddRecordDraft.maxNotesLength)
    }

    func test_submit_keepsRatingNilWhenUnset() async {
        let repo = RecordRepositoryMock(clock: { Self.now })
        let (vm, _) = makeContainer(repository: repo)
        fillValidDraft(vm)

        await vm.submit()

        XCTAssertNil(vm.savedRecord?.rating)
    }

    // MARK: - Free coffee (C108)

    func test_homePlaceType_defaultsToFreeUntilUserTypesPrice() {
        let (vm, _) = makeContainer()
        vm.setPlaceType(id: AddRecordDraft.homePlaceTypeID)
        vm.placeTypeDidChange()
        XCTAssertTrue(vm.draft.isFree)

        vm.setPlaceType(id: "cafe")
        vm.placeTypeDidChange()
        XCTAssertFalse(vm.draft.isFree)

        vm.setPriceText("2")
        vm.setPlaceType(id: AddRecordDraft.homePlaceTypeID)
        vm.placeTypeDidChange()
        XCTAssertFalse(vm.draft.isFree, "a typed price is a choice the default must not override")
    }

    /// 2026-12-16: "Only me" picked by hand survives a place change.
    func test_feedChoice_homeDefaultsToPrivate_untilChosen() {
        let (vm, _) = makeContainer()
        vm.setPlaceType(id: AddRecordDraft.homePlaceTypeID)
        vm.placeTypeDidChange()
        XCTAssertFalse(vm.draft.sharesToFeed)

        vm.setSharesToFeed(true)
        vm.setPlaceType(id: "cafe")
        vm.placeTypeDidChange()
        vm.setPlaceType(id: AddRecordDraft.homePlaceTypeID)
        vm.placeTypeDidChange()
        XCTAssertTrue(vm.draft.sharesToFeed, "a chosen answer is not overridden")
    }

    /// 2026-12-20: coffee over a day old goes in as "Only me", like the server rule.
    func test_backdatedForFeed_overADayBeforeSaving() {
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            clock: { Self.now },
            showsFeedChoice: true
        )
        vm.draft.date = Self.now.addingTimeInterval(-23 * 3600)
        XCTAssertFalse(vm.isBackdatedForFeed)
        vm.draft.date = Self.now.addingTimeInterval(-25 * 3600)
        XCTAssertTrue(vm.isBackdatedForFeed)
        XCTAssertTrue(vm.draft.sharesToFeed, "the choice is kept for when the date comes back")
    }

    /// 2026-12-16: a record taken out of the feed opens as "Only me".
    func test_editingAPrivateRecord_showsOnlyMe() {
        let record = Record.fixture().sharingToFeed(false)
        let vm = AddRecordViewModel(
            userID: record.userID,
            recordRepository: RecordRepositoryMock(seed: [record]),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            editingRecord: record,
            showsFeedChoice: true
        )
        XCTAssertFalse(vm.draft.sharesToFeed)
        vm.placeTypeDidChange()
        XCTAssertFalse(vm.draft.sharesToFeed)
    }

    func test_manualFree_survivesLeavingHome() {
        let (vm, _) = makeContainer()
        vm.setFree(true)
        vm.setPlaceType(id: "cafe")
        vm.placeTypeDidChange()
        XCTAssertTrue(vm.draft.isFree)
    }

    func test_freeDraft_isSubmittable() {
        let (vm, _) = makeContainer()
        fillValidDraft(vm)
        vm.draft.priceAmountText = ""
        XCTAssertFalse(vm.canSubmit)
        vm.setFree(true)
        XCTAssertTrue(vm.canSubmit)
    }
}

// MARK: - ThrowingRecordRepository

/// Tiny test-local repo that always throws on `create`. Read APIs are
/// unused by the AddRecord flow but we implement them with sensible
/// defaults so the type satisfies the protocol.
private final class ThrowingRecordRepository: RecordRepository, @unchecked Sendable {
    private let error: RecordRepositoryError

    init(error: RecordRepositoryError) {
        self.error = error
    }

    func create(_ record: Record) async throws -> Record { throw error }
    func update(_ record: Record) async throws -> Record { throw error }
    func delete(id: UUID) async throws { throw error }
    func fetch(id: UUID) async throws -> Record { throw error }
    func fetchPage(limit: Int, cursor: String?) async throws -> RecordPage { throw error }
    func observeAll() -> AsyncStream<[Record]> {
        AsyncStream { continuation in continuation.finish() }
    }
}

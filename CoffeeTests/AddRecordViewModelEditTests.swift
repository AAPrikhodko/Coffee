import XCTest
@testable import Coffee

/// VM-level tests for editing an existing record (C101b).
///
/// Three things separate an edit from a create, and each one is a way
/// to silently destroy a user's data if it goes wrong:
///
/// 1. **Seeding.** The form has to open on the record's own values,
///    not on a blank draft or on the smart-defaults memory.
/// 2. **Identity.** Submit must update the record in place, keeping
///    its id and `createdAt`, rather than creating a duplicate.
/// 3. **Photos.** Existing blobs must survive untouched, new ones get
///    uploaded, and detached ones get deleted from Storage — nothing
///    else in the system will ever collect them.
@MainActor
final class AddRecordViewModelEditTests: XCTestCase {

    private static let userID = "u1"
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)
    private static let createdAt = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - Seeding

    func test_init_withEditingRecord_seedsDraftFromRecord() {
        let record = makeRecord(
            price: Money(amount: Decimal(string: "4.20")!, currencyCode: "EUR"),
            rating: 4,
            notes: "Best flat white on the street"
        )
        let vm = makeVM(editing: record)

        XCTAssertTrue(vm.isEditing)
        XCTAssertEqual(vm.draft.drinkTypeID, record.drinkTypeID)
        XCTAssertEqual(vm.draft.drinkSizeID, record.drinkSizeID)
        XCTAssertEqual(vm.draft.priceAmountText, "4.20")
        XCTAssertEqual(vm.draft.currencyCode, "EUR")
        XCTAssertEqual(vm.draft.date, record.date)
        XCTAssertEqual(vm.draft.place, record.place)
        XCTAssertEqual(vm.draft.placeTypeID, record.place.placeTypeID)
        XCTAssertEqual(vm.draft.rating, 4)
        XCTAssertEqual(vm.draft.notes, "Best flat white on the street")
    }

    func test_init_withoutEditingRecord_isNotEditing() {
        XCTAssertFalse(makeVM().isEditing)
    }

    /// The numpad emits a dot regardless of locale, so a seeded price
    /// has to match — otherwise the user opens the form and starts
    /// backspacing through a separator they never typed.
    func test_seededPriceText_usesDotAndCurrencyPrecision() {
        XCTAssertEqual(
            AddRecordDraft.priceText(Money(amount: 1234.5, currencyCode: "USD")),
            "1234.50",
            "No grouping separator, and padded so a price reads as a price"
        )
        XCTAssertEqual(
            AddRecordDraft.priceText(Money(amount: 250, currencyCode: "JPY")),
            "250",
            "JPY has no minor unit — seeding 250.00 would be wrong"
        )
        XCTAssertEqual(
            AddRecordDraft.priceText(Money(amount: 3, currencyCode: "USD")),
            "3.00"
        )
    }

    func test_init_withEditingRecord_seedsPhotosAsRemote() {
        let record = makeRecord(photoURLs: [Self.photoA, Self.photoB])
        let vm = makeVM(editing: record)

        XCTAssertEqual(vm.draftPhotos.count, 2)
        XCTAssertEqual(vm.draftPhotos.map(\.uploadedURL?.absoluteString), [Self.photoA, Self.photoB])
        XCTAssertNil(vm.draftPhotos[0].pendingJPEGData)
    }

    // MARK: - Identity

    func test_submit_whenEditing_updatesInPlace() async {
        let record = makeRecord(notes: "original")
        let repo = RecordRepositoryMock(seed: [record], clock: { Self.now })
        let vm = makeVM(editing: record, recordRepository: repo)

        vm.draft.notes = "edited"
        vm.draft.rating = 5
        await vm.submit()

        XCTAssertNil(vm.topLevelError)
        guard let saved = vm.savedRecord else { return XCTFail("Expected savedRecord") }
        XCTAssertEqual(saved.id, record.id, "Editing must not mint a new record")
        XCTAssertEqual(saved.createdAt, record.createdAt, "Creation stamp belongs to the original")
        XCTAssertEqual(saved.notes, "edited")
        XCTAssertEqual(saved.rating, 5)

        let page = try? await repo.fetchPage(limit: 10, cursor: nil)
        XCTAssertEqual(page?.records.count, 1, "Update must not leave a duplicate behind")
    }

    /// A record that predates the user's registration (there are a few
    /// in the wild, see `dev-account-orphan-records`) must not be
    /// saveable without fixing the date — the same rule that applies
    /// to new records.
    func test_submit_whenEditing_stillEnforcesRegistrationFloor() async {
        let record = makeRecord()
        let repo = RecordRepositoryMock(seed: [record], clock: { Self.now })
        let vm = makeVM(
            editing: record,
            recordRepository: repo,
            registeredAt: record.date.addingTimeInterval(60 * 60 * 48)
        )

        await vm.submit()

        XCTAssertNil(vm.savedRecord)
        XCTAssertEqual(vm.topLevelError, .invalidDraft)
    }

    // MARK: - Photos

    func test_submit_whenEditing_keepsExistingPhotosWithoutReuploading() async {
        let record = makeRecord(photoURLs: [Self.photoA, Self.photoB])
        let upload = PhotoUploadServiceMock()
        let vm = makeVM(
            editing: record,
            recordRepository: RecordRepositoryMock(seed: [record], clock: { Self.now }),
            photoUploadService: upload
        )

        await vm.submit()

        XCTAssertEqual(vm.savedRecord?.photoURLs, [Self.photoA, Self.photoB])
        XCTAssertTrue(upload.uploadCalls.isEmpty, "Untouched photos must not be re-uploaded")
        XCTAssertTrue(upload.deleteCalls.isEmpty, "Untouched photos must not be deleted")
    }

    func test_submit_whenEditing_uploadsOnlyTheAddedPhoto() async {
        let record = makeRecord(photoURLs: [Self.photoA])
        let upload = PhotoUploadServiceMock()
        let vm = makeVM(
            editing: record,
            recordRepository: RecordRepositoryMock(seed: [record], clock: { Self.now }),
            entitlementsService: PremiumEntitlementsService(),
            photoUploadService: upload
        )

        XCTAssertTrue(vm.addDraftPhoto(jpegData: Data([0xAA])))
        await vm.submit()

        XCTAssertEqual(upload.uploadCalls.count, 1)
        guard let saved = vm.savedRecord else { return XCTFail("Expected savedRecord") }
        XCTAssertEqual(saved.photoURLs.count, 2)
        XCTAssertEqual(saved.photoURLs.first, Self.photoA, "Existing photo keeps its place and URL")
        XCTAssertTrue(upload.deleteCalls.isEmpty)
    }

    func test_submit_whenEditing_deletesBlobOfRemovedPhoto() async {
        let record = makeRecord(photoURLs: [Self.photoA, Self.photoB])
        let upload = PhotoUploadServiceMock()
        let vm = makeVM(
            editing: record,
            recordRepository: RecordRepositoryMock(seed: [record], clock: { Self.now }),
            photoUploadService: upload
        )

        vm.removeDraftPhoto(id: vm.draftPhotos[0].id)
        await vm.submit()

        XCTAssertEqual(vm.savedRecord?.photoURLs, [Self.photoB])
        XCTAssertEqual(
            upload.deleteCalls.map(\.absoluteString),
            [Self.photoA],
            "The detached blob is nobody else's job to collect"
        )
    }

    func test_submit_whenEditing_removingEveryPhotoClearsTheRecord() async {
        let record = makeRecord(photoURLs: [Self.photoA])
        let upload = PhotoUploadServiceMock()
        let vm = makeVM(
            editing: record,
            recordRepository: RecordRepositoryMock(seed: [record], clock: { Self.now }),
            photoUploadService: upload
        )

        vm.removeDraftPhoto(id: vm.draftPhotos[0].id)
        await vm.submit()

        XCTAssertEqual(vm.savedRecord?.photoURLs, [], "An empty list means empty, not unchanged")
        XCTAssertEqual(upload.deleteCalls.map(\.absoluteString), [Self.photoA])
    }

    /// The failure that would hurt most: a new photo fails to upload,
    /// and cleanup runs anyway, taking the user's original photos with
    /// it even though nothing was saved.
    func test_submit_whenEditing_uploadFailureLeavesExistingPhotosAlone() async {
        let record = makeRecord(photoURLs: [Self.photoA])
        let upload = AlwaysFailingUploadService()
        let repo = RecordRepositoryMock(seed: [record], clock: { Self.now })
        let vm = makeVM(
            editing: record,
            recordRepository: repo,
            entitlementsService: PremiumEntitlementsService(),
            photoUploadService: upload
        )

        _ = vm.addDraftPhoto(jpegData: Data([0xAA]))
        await vm.submit()

        XCTAssertNil(vm.savedRecord)
        XCTAssertTrue(upload.deleteCalls.isEmpty, "Nothing was saved, so nothing may be deleted")
        let stored = try? await repo.fetch(id: record.id)
        XCTAssertEqual(stored?.photoURLs, [Self.photoA])
    }

    // MARK: - Helpers

    private static let photoA = "https://mock.coffee.app/users/u1/records/r/photo_0.jpg"
    private static let photoB = "https://mock.coffee.app/users/u1/records/r/photo_1.jpg"

    private func makeRecord(
        price: Money = Money(amount: Decimal(string: "3.50")!, currencyCode: "USD"),
        rating: Int? = nil,
        notes: String? = nil,
        photoURLs: [String] = []
    ) -> Record {
        Record(
            userID: Self.userID,
            drinkTypeID: "americano",
            drinkSizeID: "ml250",
            price: price,
            date: Self.now.addingTimeInterval(-3600),
            place: .fixture,
            rating: rating,
            notes: notes,
            createdAt: Self.createdAt,
            updatedAt: Self.createdAt,
            photoURLs: photoURLs
        )
    }

    private func makeVM(
        editing record: Record? = nil,
        recordRepository: RecordRepository = RecordRepositoryMock(),
        entitlementsService: EntitlementsService = FreeEntitlementsService(),
        photoUploadService: PhotoUploadService = PhotoUploadServiceMock(),
        registeredAt: Date = .distantPast
    ) -> AddRecordViewModel {
        AddRecordViewModel(
            userID: Self.userID,
            registeredAt: registeredAt,
            recordRepository: recordRepository,
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            entitlementsService: entitlementsService,
            photoUploadService: photoUploadService,
            editingRecord: record,
            clock: { Self.now }
        )
    }
}

// MARK: - Test fakes

/// Fails every upload. Used to prove that a failed save leaves the
/// record's existing photos in Storage.
private final class AlwaysFailingUploadService: PhotoUploadService, @unchecked Sendable {
    private let lock = NSLock()
    private var _deleteCalls: [URL] = []

    var deleteCalls: [URL] {
        lock.lock(); defer { lock.unlock() }
        return _deleteCalls
    }

    func upload(jpegData: Data, userID: String, recordID: UUID, photoID: UUID) async throws -> URL {
        throw PhotoUploadError.offline
    }

    func delete(url: URL) async throws {
        lock.lock()
        _deleteCalls.append(url)
        lock.unlock()
    }
}

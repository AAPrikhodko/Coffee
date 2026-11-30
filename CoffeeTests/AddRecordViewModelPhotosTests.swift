import XCTest
@testable import Coffee

/// VM-level tests for the photo flow (Phase 3 / C36).
///
/// Two surfaces matter:
///
/// 1. **Picker gate.** `requestAddPhoto()` and `addDraftPhoto(...)`
///    must populate `paywallBlock` at the cap and refuse to append.
/// 2. **Submit pipeline.** `submit()` must upload all draftPhotos
///    in order, write the resulting URLs into `Record.photoURLs`,
///    and roll back already-uploaded blobs when a later upload
///    fails.
@MainActor
final class AddRecordViewModelPhotosTests: XCTestCase {

    private static let userID = "u1"
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)

    // MARK: - Picker gate

    func test_requestAddPhoto_allowsBelowLimit() {
        let vm = makeFreeVM()
        XCTAssertTrue(vm.requestAddPhoto())
        XCTAssertNil(vm.paywallBlock)
    }

    func test_requestAddPhoto_blocksAtFreeLimit() {
        let vm = makeFreeVM()
        XCTAssertTrue(vm.addDraftPhoto(jpegData: Data([0x01])))
        XCTAssertEqual(vm.draftPhotos.count, 1)

        let allowed = vm.requestAddPhoto()
        XCTAssertFalse(allowed)
        XCTAssertEqual(vm.paywallBlock, .photoLimitReached(limit: 1, current: 1))
    }

    func test_canAddPhoto_flipsAtLimitWithoutRaisingPaywall() {
        let vm = makeFreeVM()
        XCTAssertTrue(vm.canAddPhoto)

        XCTAssertTrue(vm.addDraftPhoto(jpegData: Data([0x01])))

        XCTAssertFalse(vm.canAddPhoto)
        XCTAssertNil(vm.paywallBlock)
    }

    func test_addDraftPhoto_blocksAtLimit() {
        let vm = makeFreeVM()
        XCTAssertTrue(vm.addDraftPhoto(jpegData: Data([0x01])))

        let appended = vm.addDraftPhoto(jpegData: Data([0x02]))

        XCTAssertFalse(appended)
        XCTAssertEqual(vm.draftPhotos.count, 1)
        XCTAssertEqual(vm.paywallBlock, .photoLimitReached(limit: 1, current: 1))
    }

    func test_removeDraftPhoto_freesSlot() {
        let vm = makeFreeVM()
        XCTAssertTrue(vm.addDraftPhoto(jpegData: Data([0x01])))
        let id = vm.draftPhotos.first!.id

        vm.removeDraftPhoto(id: id)

        XCTAssertEqual(vm.draftPhotos.count, 0)
        XCTAssertTrue(vm.requestAddPhoto())
    }

    func test_launch_blocksSecondPhotoWithoutRaisingPaywall() {
        let vm = makeVM(entitlementsService: LaunchEntitlementsService())
        XCTAssertTrue(vm.addDraftPhoto(jpegData: Data([0x01])))

        XCTAssertFalse(vm.requestAddPhoto())
        XCTAssertFalse(vm.addDraftPhoto(jpegData: Data([0x02])))

        XCTAssertEqual(vm.draftPhotos.count, 1)
        XCTAssertFalse(vm.offersUpgrade)
        XCTAssertNil(vm.paywallBlock)
    }

    func test_premium_atHardCap_doesNotRaisePaywall() {
        let vm = makeVM(entitlementsService: PremiumEntitlementsService())
        for i in 0..<Record.maxPhotoCount {
            _ = vm.addDraftPhoto(jpegData: Data([UInt8(i)]))
        }

        XCTAssertFalse(vm.requestAddPhoto())
        XCTAssertNil(vm.paywallBlock)
    }

    func test_premium_addsBeyondFreeLimit() {
        let vm = makeVM(entitlementsService: PremiumEntitlementsService())
        for i in 0..<5 {
            XCTAssertTrue(vm.addDraftPhoto(jpegData: Data([UInt8(i)])), "photo \(i)")
        }
        XCTAssertEqual(vm.draftPhotos.count, 5)
    }

    // MARK: - Submit pipeline

    func test_submit_uploadsPhotosAndStampsRecord() async {
        let mockUpload = PhotoUploadServiceMock()
        let recordRepo = RecordRepositoryMock(clock: { Self.now })
        let vm = makeVM(
            recordRepository: recordRepo,
            entitlementsService: PremiumEntitlementsService(),
            photoUploadService: mockUpload
        )
        fillValidDraft(vm)
        _ = vm.addDraftPhoto(jpegData: Data([0xAA, 0xBB]))
        _ = vm.addDraftPhoto(jpegData: Data([0xCC]))

        await vm.submit()

        XCTAssertNil(vm.topLevelError)
        guard let saved = vm.savedRecord else {
            return XCTFail("Expected savedRecord")
        }
        XCTAssertEqual(saved.photoURLs.count, 2)

        // Each blob is named after its own photo (C101b), and the
        // record's URL order must follow the order they were picked in.
        let calls = mockUpload.uploadCalls
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.map(\.photoID), vm.draftPhotos.map(\.id))
        for (url, photo) in zip(saved.photoURLs, vm.draftPhotos) {
            XCTAssertTrue(
                url.contains("photo_\(photo.id.uuidString).jpg"),
                "got \(url)"
            )
        }
        XCTAssertEqual(calls[0].recordID, saved.id, "Storage path must key off the same id")
    }

    func test_submit_withNoDraftPhotos_skipsUpload() async {
        let mockUpload = PhotoUploadServiceMock()
        let vm = makeVM(photoUploadService: mockUpload)
        fillValidDraft(vm)

        await vm.submit()

        XCTAssertNil(vm.topLevelError)
        XCTAssertEqual(vm.savedRecord?.photoURLs, [])
        XCTAssertTrue(mockUpload.uploadCalls.isEmpty, "Upload service must not be touched when there are no draft photos")
    }

    func test_submit_uploadFailureRollsBackPriorUploads() async {
        let failingUpload = FailingAfterUploadService(failAfter: 1)
        let vm = makeVM(
            entitlementsService: PremiumEntitlementsService(),
            photoUploadService: failingUpload
        )
        fillValidDraft(vm)
        _ = vm.addDraftPhoto(jpegData: Data([0x01]))
        _ = vm.addDraftPhoto(jpegData: Data([0x02]))

        await vm.submit()

        XCTAssertNil(vm.savedRecord, "Record must NOT persist when upload fails")
        guard case .photoUploadFailed = vm.topLevelError else {
            return XCTFail("Expected photoUploadFailed, got \(String(describing: vm.topLevelError))")
        }
        XCTAssertEqual(failingUpload.deleteCalls.count, 1, "First upload must be rolled back after second fails")
    }

    // MARK: - Helpers

    private func makeFreeVM() -> AddRecordViewModel {
        makeVM(entitlementsService: FreeEntitlementsService())
    }

    private func makeVM(
        recordRepository: RecordRepository = RecordRepositoryMock(),
        entitlementsService: EntitlementsService = FreeEntitlementsService(),
        photoUploadService: PhotoUploadService = PhotoUploadServiceMock()
    ) -> AddRecordViewModel {
        AddRecordViewModel(
            userID: Self.userID,
            recordRepository: recordRepository,
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            entitlementsService: entitlementsService,
            photoUploadService: photoUploadService,
            clock: { Self.now }
        )
    }

    private func fillValidDraft(_ vm: AddRecordViewModel) {
        vm.setDrinkType(id: "americano")
        vm.setDrinkSize(id: "ml250")
        vm.setPlaceType(id: "cafe")
        vm.draft.priceAmountText = "3.50"
        vm.draft.date = Self.now.addingTimeInterval(-3600)
        vm.setPlace(.fixture)
    }
}

// MARK: - Test fakes

/// A `PhotoUploadService` that succeeds on the first `failAfter`
/// uploads, then throws `.offline`. Used by the rollback test to
/// trigger the error path mid-batch.
private final class FailingAfterUploadService: PhotoUploadService, @unchecked Sendable {
    private let lock = NSLock()
    private var _uploadIndex = 0
    private var _deleteCalls: [URL] = []
    let failAfter: Int

    init(failAfter: Int) {
        self.failAfter = failAfter
    }

    var deleteCalls: [URL] {
        lock.lock(); defer { lock.unlock() }
        return _deleteCalls
    }

    func upload(jpegData: Data, userID: String, recordID: UUID, photoID: UUID) async throws -> URL {
        lock.lock()
        let current = _uploadIndex
        _uploadIndex += 1
        lock.unlock()

        if current >= failAfter {
            throw PhotoUploadError.offline
        }
        return URL(string: "https://test.coffee.app/users/\(userID)/records/\(recordID.uuidString)/photo_\(photoID.uuidString).jpg")!
    }

    func delete(url: URL) async throws {
        lock.lock()
        _deleteCalls.append(url)
        lock.unlock()
    }
}

import XCTest
@testable import Coffee

/// Behavioural tests for `PhotoUploadServiceMock`. The mock is the
/// preview/test default in `ServiceContainer.preview()` and the
/// fallback in `AddRecordViewModel`'s init, so a regression here
/// would corrupt every preview's photo path.
final class PhotoUploadServiceMockTests: XCTestCase {

    func test_upload_returnsURLContainingPathComponents() async throws {
        let mock = PhotoUploadServiceMock()
        let recordID = UUID()
        let photoID = UUID()
        let url = try await mock.upload(
            jpegData: Data(repeating: 0xAA, count: 100),
            userID: "uid-42",
            recordID: recordID,
            photoID: photoID
        )
        let absolute = url.absoluteString
        XCTAssertTrue(absolute.contains("uid-42"), "URL must include userID — got \(absolute)")
        XCTAssertTrue(absolute.contains(recordID.uuidString), "URL must include recordID")
        XCTAssertTrue(
            absolute.contains("photo_\(photoID.uuidString).jpg"),
            "URL must be named after the photo"
        )
    }

    func test_upload_recordsCallHistory() async throws {
        let mock = PhotoUploadServiceMock()
        let second = UUID()
        _ = try await mock.upload(jpegData: Data([0x01]), userID: "u1", recordID: UUID(), photoID: UUID())
        _ = try await mock.upload(jpegData: Data([0x02, 0x03]), userID: "u1", recordID: UUID(), photoID: second)

        let calls = mock.uploadCalls
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.first?.bytes, 1)
        XCTAssertEqual(calls.last?.bytes, 2)
        XCTAssertEqual(calls.last?.photoID, second)
    }

    func test_delete_isRecorded() async throws {
        let mock = PhotoUploadServiceMock()
        let url = URL(string: "https://example.com/photo.jpg")!
        try await mock.delete(url: url)
        XCTAssertEqual(mock.deleteCalls, [url])
    }
}

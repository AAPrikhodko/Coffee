import Foundation

/// In-memory `PhotoUploadService` used by SwiftUI previews and tests.
///
/// Behaves like a happy-path Storage: every upload immediately yields
/// a synthesised `https://example.com/...` URL, every delete is a
/// no-op. Tests that need to assert error paths can swap this for a
/// `ThrowingPhotoUploadService` (defined per-test, not here, so test
/// fakes never leak into the production binary).
public final class PhotoUploadServiceMock: PhotoUploadService, AvatarUploadService, @unchecked Sendable {

    private let lock = NSLock()
    private var _uploadCalls: [(userID: String, recordID: UUID, photoID: UUID, bytes: Int)] = []
    private var _deleteCalls: [URL] = []

    public init() {}

    public var uploadCalls: [(userID: String, recordID: UUID, photoID: UUID, bytes: Int)] {
        lock.lock(); defer { lock.unlock() }
        return _uploadCalls
    }

    public var deleteCalls: [URL] {
        lock.lock(); defer { lock.unlock() }
        return _deleteCalls
    }

    public func upload(
        jpegData: Data,
        userID: String,
        recordID: UUID,
        photoID: UUID
    ) async throws -> URL {
        lock.lock()
        _uploadCalls.append((userID, recordID, photoID, jpegData.count))
        lock.unlock()
        // Mirror the live service's path layout so tests can assert
        // shape, not just "some URL came back".
        let path = "users/\(userID)/records/\(recordID.uuidString)/photo_\(photoID.uuidString).jpg"
        guard let url = URL(string: "https://mock.coffee.app/\(path)") else {
            throw PhotoUploadError.underlying("Mock failed to build URL for \(path)")
        }
        return url
    }

    public func uploadAvatar(jpegData: Data, userID: String, avatarID: UUID) async throws -> URL {
        let path = "users/\(userID)/avatar/avatar_\(avatarID.uuidString).jpg"
        guard let url = URL(string: "https://mock.coffee.app/\(path)") else {
            throw PhotoUploadError.underlying("Mock failed to build URL for \(path)")
        }
        return url
    }

    public func delete(url: URL) async throws {
        lock.lock()
        _deleteCalls.append(url)
        lock.unlock()
    }
}

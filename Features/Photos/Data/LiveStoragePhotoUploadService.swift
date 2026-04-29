import Foundation
import FirebaseStorage

/// Production `PhotoUploadService` backed by Firebase Storage.
///
/// Storage layout
/// --------------
///
/// `/users/{uid}/records/{recordID}/photo_{index}.jpg`
///
/// Owner-only read/write enforced by `storage.rules`. The bucket is
/// the project's default Storage bucket — same one configured via
/// `GoogleService-Info.plist`. The path is fully deterministic from
/// the record's identity, so a future "list all photos for record X"
/// call doesn't need a separate index.
///
/// Concurrency
/// -----------
///
/// `Storage` and `StorageReference` are documented as thread-safe by
/// Firebase. The service is `@unchecked Sendable` for the same
/// reason as `FirestoreFXService` — the SDK isn't formally annotated
/// `Sendable` but is safe to share across actor boundaries.
public final class LiveStoragePhotoUploadService: PhotoUploadService, @unchecked Sendable {

    // MARK: - Dependencies

    private let storage: Storage

    public init(storage: Storage = .storage()) {
        self.storage = storage
    }

    // MARK: - Path building

    /// Returns the canonical Storage reference for a single photo.
    /// Exposed `static` so tests in this module can assert on it
    /// without round-tripping through the SDK.
    public static func path(userID: String, recordID: UUID, index: Int) -> String {
        "users/\(userID)/records/\(recordID.uuidString)/photo_\(index).jpg"
    }

    // MARK: - Upload

    public func upload(
        jpegData: Data,
        userID: String,
        recordID: UUID,
        index: Int
    ) async throws -> URL {
        let path = Self.path(userID: userID, recordID: recordID, index: index)
        let ref = storage.reference(withPath: path)

        // Tell Firebase the content type explicitly — without this
        // the SDK falls back to `application/octet-stream`, which
        // breaks browsers / image-viewers that key off MIME.
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"

        do {
            // `putDataAsync` is the Swift-native API; it bridges the
            // observable progress block into structured concurrency.
            _ = try await ref.putDataAsync(jpegData, metadata: metadata)
        } catch {
            throw Self.translate(error)
        }

        do {
            return try await ref.downloadURL()
        } catch {
            throw Self.translate(error)
        }
    }

    // MARK: - Delete

    public func delete(url: URL) async throws {
        // Storage SDK lets us resolve a `StorageReference` straight
        // from the public download URL, which is what the rest of
        // the app stores. Avoids us having to round-trip through the
        // raw path on the call site.
        let ref = storage.reference(forURL: url.absoluteString)
        do {
            try await ref.delete()
        } catch {
            throw Self.translate(error)
        }
    }

    // MARK: - Error mapping

    /// Translates Firebase Storage's `NSError` codes onto the small
    /// `PhotoUploadError` surface. Anything we don't explicitly
    /// recognise is funneled into `.underlying` with the description
    /// — that keeps log forensics workable while production stays
    /// `Sendable`-clean.
    private static func translate(_ error: Error) -> PhotoUploadError {
        let ns = error as NSError
        guard ns.domain == StorageErrorDomain else {
            return .underlying(String(describing: error))
        }
        // `StorageErrorCode` mirrors the server-side reason. We only
        // map the cases we'd surface differently in copy — everything
        // else is "something went wrong, retry".
        switch ns.code {
        case StorageErrorCode.unauthorized.rawValue,
             StorageErrorCode.unauthenticated.rawValue:
            return .permissionDenied
        case StorageErrorCode.retryLimitExceeded.rawValue:
            return .offline
        case StorageErrorCode.quotaExceeded.rawValue:
            return .sizeExceeded(maxBytes: PhotoProcessor.maxJPEGBytes)
        default:
            return .underlying(String(describing: error))
        }
    }
}

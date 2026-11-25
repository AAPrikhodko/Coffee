import Foundation
import FirebaseStorage
import os

/// Production `PhotoUploadService` backed by Firebase Storage.
///
/// Storage layout
/// --------------
///
/// `/users/{uid}/records/{recordID}/photo_{photoID}.jpg`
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
public final class LiveStoragePhotoUploadService: PhotoUploadService, AvatarUploadService, @unchecked Sendable {

    /// Firebase REST layer reports missing default bucket / disabled
    /// Storage product as HTTP 404 with this NSError domain (not
    /// `StorageErrorDomain`).
    private static let googleHTTPStatusDomain = "com.google.HTTPStatus"

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Coffee",
        category: "LiveStoragePhotoUpload"
    )

    // MARK: - Dependencies

    private let storage: Storage

    public init(storage: Storage = .storage()) {
        self.storage = storage
    }

    // MARK: - Path building

    /// Returns the canonical Storage reference for a single photo.
    /// Exposed `static` so tests in this module can assert on it
    /// without round-tripping through the SDK.
    public static func path(userID: String, recordID: UUID, photoID: UUID) -> String {
        "users/\(userID)/records/\(recordID.uuidString)/photo_\(photoID.uuidString).jpg"
    }

    // MARK: - Upload

    public func upload(
        jpegData: Data,
        userID: String,
        recordID: UUID,
        photoID: UUID
    ) async throws -> URL {
        try await put(jpegData, at: Self.path(userID: userID, recordID: recordID, photoID: photoID))
    }

    private func put(_ jpegData: Data, at path: String) async throws -> URL {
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
            Self.logFailure(error, path: path, phase: "putData")
            throw Self.translate(error)
        }

        do {
            return try await ref.downloadURL()
        } catch {
            Self.logFailure(error, path: path, phase: "downloadURL")
            throw Self.translate(error)
        }
    }

    // MARK: - Avatar

    public static func avatarPath(userID: String, avatarID: UUID) -> String {
        "users/\(userID)/avatar/avatar_\(avatarID.uuidString).jpg"
    }

    public func uploadAvatar(jpegData: Data, userID: String, avatarID: UUID) async throws -> URL {
        try await put(jpegData, at: Self.avatarPath(userID: userID, avatarID: avatarID))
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
            Self.logFailure(error, path: url.absoluteString, phase: "delete")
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
        let ns = rootNSError(for: error)
        // Missing bucket / Storage never enabled in Firebase Console.
        if ns.domain == googleHTTPStatusDomain, ns.code == 404 {
            return .storageNotProvisioned
        }
        guard ns.domain == StorageErrorDomain else {
            if let offline = mapURLError(ns) { return offline }
            return .underlying(ns.localizedDescription)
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
            return .underlying(ns.localizedDescription)
        }
    }

    /// Firebase often nests the real failure under `NSUnderlyingErrorKey`.
    private static func rootNSError(for error: Error, depth: Int = 0) -> NSError {
        let ns = error as NSError
        guard depth < 5,
              let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error else {
            return ns
        }
        return rootNSError(for: underlying, depth: depth + 1)
    }

    private static func mapURLError(_ ns: NSError) -> PhotoUploadError? {
        guard ns.domain == NSURLErrorDomain else { return nil }
        switch ns.code {
        case NSURLErrorNotConnectedToInternet,
             NSURLErrorNetworkConnectionLost,
             NSURLErrorDataNotAllowed,
             NSURLErrorCannotFindHost,
             NSURLErrorCannotConnectToHost,
             NSURLErrorDNSLookupFailed,
             NSURLErrorTimedOut,
             NSURLErrorInternationalRoamingOff,
             NSURLErrorCallIsActive:
            return .offline
        default:
            return nil
        }
    }

    private static func logFailure(_ error: Error, path: String, phase: String) {
        let ns = rootNSError(for: error)
        log.error(
            "Storage \(phase, privacy: .public) failed domain=\(ns.domain, privacy: .public) code=\(ns.code, privacy: .public) path=\(path, privacy: .public) — \(ns.localizedDescription, privacy: .public)"
        )
    }
}

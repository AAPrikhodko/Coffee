import Foundation

// MARK: - Errors

/// Surface error type for photo uploads. Maps every back-end concern
/// (Storage permissions, network, server-side size cap, malformed
/// data) onto a small, user-actionable enum so the AddRecord layer
/// can render copy without switching on `NSError`.
public enum PhotoUploadError: Error, Equatable, Sendable {
    /// Caller doesn't own the target path. With our Storage rules in
    /// place this should only fire on a misconfigured DI test —
    /// production traffic always owns its own folder.
    case permissionDenied

    /// Network call failed because the device went offline mid-upload.
    /// The form treats this as recoverable: stay on the photo, show
    /// an inline retry, don't drop the user's data.
    case offline

    /// The encoded JPEG exceeded the size cap enforced by the server
    /// rule. We resize before upload to 1080 px JPEG q=0.8 which
    /// almost always fits comfortably under the cap; a stray high-
    /// detail PNG conversion edge-case can still trip it.
    case sizeExceeded(maxBytes: Int)

    /// Default Storage bucket does not exist or Firebase Storage was
    /// never enabled for the project. The iOS SDK surfaces this as
    /// `com.google.HTTPStatus` code 404 on upload — not a rules issue.
    case storageNotProvisioned

    /// Any other Firebase / framework failure. We carry the
    /// `String(describing:)` form so logs preserve context without
    /// retaining a non-`Sendable` `NSError`.
    case underlying(String)
}

// MARK: - Service

/// Single seam that uploads a JPEG payload for a record's photo to
/// Firebase Storage and returns the publicly readable download URL.
///
/// Why a protocol
/// --------------
///
/// 1. Tests don't want to spin up Firebase Storage emulator just to
///    verify VM submit-flow ordering.
/// 2. Previews need a deterministic mock so screens render with
///    "uploaded" thumbnails without network noise.
/// 3. The live implementation depends on `UIImage` for processing
///    elsewhere, but the upload itself takes raw `Data` — keeps the
///    seam small and easy to fake.
///
/// All members are async — the live impl talks to Firebase Storage
/// over the network, the mock yields immediately. The view model
/// handles cancellation by interrupting the parent task.
public protocol PhotoUploadService: Sendable {

    /// Uploads a JPEG payload to the canonical record path
    /// `/users/{userID}/records/{recordID}/photo_{photoID}.jpg` and
    /// returns the public download URL.
    ///
    /// Named after the photo, not its position
    /// ---------------------------------------
    ///
    /// The path used to encode the index in `Record.photoURLs`, which
    /// worked for as long as records were only ever created. Editing
    /// breaks it: remove the first of three photos and add one, and
    /// there is no way to pick a free index without parsing it back
    /// out of a percent-encoded Firebase download URL — and picking
    /// the obvious one overwrites a blob that is still in use.
    ///
    /// A per-photo id has no such failure mode: names never collide,
    /// removing one photo cannot disturb another, and display order
    /// already lives in `Record.photoURLs` rather than in filenames.
    ///
    /// - Parameters:
    ///   - jpegData: Already-resized JPEG bytes (q≈0.8, ≤1080px).
    ///     The processor in this module emits this exact shape.
    ///   - userID: Authenticated user's UID. Repeats `recordID`'s
    ///     parent — passed explicitly so the service can build the
    ///     path without inspecting the record document.
    ///   - recordID: Owning record id; matches the parent doc id.
    ///   - photoID: Identity of the photo being uploaded, normally
    ///     `DraftPhoto.id`. Passed in rather than minted here so the
    ///     path is a pure function of its inputs and a retry of the
    ///     same photo overwrites itself instead of leaving a twin.
    func upload(
        jpegData: Data,
        userID: String,
        recordID: UUID,
        photoID: UUID
    ) async throws -> URL

    /// Best-effort delete of a previously uploaded blob by URL. Used
    /// by the C37 cleanup pass and by the form when the user removes
    /// a photo *after* it has been uploaded (only relevant once we
    /// move to eager uploads in C36.x — lazy uploads in C36 means
    /// `submit()` never persists URLs that don't make it onto the
    /// final `Record`).
    func delete(url: URL) async throws
}

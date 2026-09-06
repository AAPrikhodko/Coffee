import Foundation

/// One photo attached to the record being composed.
///
/// Lives on the `AddRecordViewModel` (not on `AddRecordDraft`)
/// because:
///
/// 1. **Equatable cost.** `AddRecordDraft.Equatable` runs on every
///    SwiftUI tick to drive `@Bindable` change detection. Comparing
///    multi-MB `Data` payloads here would be silly — the VM-level
///    array is observed at a coarser granularity (one tick per
///    add/remove).
/// 2. **Lifetime.** A picked photo only matters from the moment the
///    user chooses it until `submit()` either uploads it or the user
///    cancels the form. It never round-trips through Firestore in
///    this shape — only the resulting URL does.
///
/// Local and remote in one type
/// ----------------------------
///
/// C101b made the form editable, and an edited record arrives with
/// photos that are already in Storage. Those could have lived in a
/// second array, but then every consumer — the carousel, the
/// entitlement count, the reorder-free ordering that decides
/// `Record.photoURLs` — would have to merge two lists and agree on
/// how they interleave. One ordered array of slots that happen to
/// know where their bytes are keeps all of that in a single place.
public struct DraftPhoto: Identifiable, Equatable, Sendable {

    /// Where this photo's bytes currently are.
    public enum Source: Equatable, Sendable {
        /// Picked on this device and not yet uploaded. Already
        /// resized by `PhotoProcessor` (long edge 1080 px, q=0.8);
        /// the view layer encodes once on pick so `submit()` doesn't
        /// have to re-encode.
        case local(jpegData: Data)
        /// Already in Storage, carried over from the record being
        /// edited. Uploading it again would burn bandwidth to
        /// produce a byte-identical blob.
        case remote(url: URL)
    }

    /// Identity of the photo, and — for local ones — the name its
    /// blob will take in Storage (`photo_{id}.jpg`). Also drives
    /// `ForEach` row stability and the `removeDraftPhoto(id:)` seam.
    public let id: UUID

    public let source: Source

    public init(id: UUID = UUID(), source: Source) {
        self.id = id
        self.source = source
    }

    public init(id: UUID = UUID(), jpegData: Data) {
        self.init(id: id, source: .local(jpegData: jpegData))
    }

    /// Bytes waiting to be uploaded, or `nil` for a photo that is
    /// already in Storage.
    public var pendingJPEGData: Data? {
        guard case let .local(jpegData) = source else { return nil }
        return jpegData
    }

    /// Where this photo already lives, or `nil` for one that has yet
    /// to be uploaded.
    public var uploadedURL: URL? {
        guard case let .remote(url) = source else { return nil }
        return url
    }
}

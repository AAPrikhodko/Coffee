import Foundation

/// One photo the user has picked but not yet persisted to Storage.
///
/// Lives on the `AddRecordViewModel` (not on `AddRecordDraft`)
/// because:
///
/// 1. **Equatable cost.** `AddRecordDraft.Equatable` runs on every
///    SwiftUI tick to drive `@Bindable` change detection. Comparing
///    multi-MB `Data` payloads here would be silly — the VM-level
///    array is observed at a coarser granularity (one tick per
///    add/remove).
/// 2. **Lifetime.** A draft photo only matters from the moment the
///    user picks it until `submit()` either uploads it or the user
///    cancels the form. It never round-trips through Firestore in
///    this shape — only the resulting URL does.
///
/// `jpegData` is already resized by `PhotoProcessor` (long edge
/// 1080 px, q=0.8). The view layer encodes once on pick; the VM
/// holds the bytes verbatim so `submit()` doesn't have to re-encode.
public struct DraftPhoto: Identifiable, Equatable, Sendable {

    /// Local-only identity, used for `ForEach` row stability and
    /// the `removeDraftPhoto(id:)` seam. Doesn't survive submit —
    /// the persisted record references photos by URL only.
    public let id: UUID

    /// Resized JPEG bytes ready for upload.
    public let jpegData: Data

    public init(id: UUID = UUID(), jpegData: Data) {
        self.id = id
        self.jpegData = jpegData
    }
}

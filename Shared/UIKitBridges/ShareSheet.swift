import SwiftUI
import UIKit

/// Thin `UIViewControllerRepresentable` wrapper around
/// `UIActivityViewController` so any SwiftUI surface can present the
/// system share sheet via plain `.sheet(isPresented:) { ShareSheet(items:) }`.
///
/// ## Why this lives in `Shared/UIKitBridges`, not next to its first call site
///
/// Originally lived as a private struct inside `RecordsSheet.swift`
/// (Phase 4 / C50 export). Phase 7 / C79 added a second consumer —
/// Settings → About → Export records as CSV — at which point keeping
/// two byte-identical copies in two files would have drifted on the
/// next iOS API change. Promoted to a shared bridge.
///
/// ## Why not `ShareLink + Transferable`?
///
/// SwiftUI's native `ShareLink(item: Transferable)` is the
/// "blessed" path on iOS 16+, but the earlier C50 implementation
/// triggered `EXC_BAD_ACCESS code=2` (stack overflow) on iOS 26
/// simulator when the `ShareLink` lived inside a sheet's toolbar.
/// Root cause: the link eagerly evaluated the `Transferable`
/// representation on every body render of the enclosing sheet,
/// which read observable VM state, which re-triggered body. The
/// imperative `Button → write file → present
/// UIActivityViewController` path below sidesteps the loop because
/// nothing happens until the user taps.
///
/// `ShareSheet` is also straightforward to test (the items array is
/// just `[Any]`) and survives every iOS major version we've seen
/// since iOS 9.
///
/// ## Usage pattern
///
/// ```swift
/// @State private var exportURL: URL?
/// @State private var isPresented = false
///
/// // Tap handler — synchronously builds the artifact and flips
/// // the sheet flag. The two flags must update in this order so
/// // the sheet always sees a non-nil URL on first body re-eval.
/// Button("Export") {
///     exportURL = try? buildArtifact()
///     isPresented = exportURL != nil
/// }
/// .sheet(isPresented: $isPresented) {
///     if let exportURL { ShareSheet(items: [exportURL]) }
/// }
/// ```
///
/// Items are immutable for the lifetime of one share — if the user
/// taps share twice, SwiftUI tears down + remakes the controller.
public struct ShareSheet: UIViewControllerRepresentable {

    public let items: [Any]
    /// `true` when something was sent or saved, `false` when closed.
    private let onFinish: ((Bool) -> Void)?

    public init(items: [Any], onFinish: ((Bool) -> Void)? = nil) {
        self.items = items
        self.onFinish = onFinish
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let onFinish {
            controller.completionWithItemsHandler = { _, completed, _, _ in onFinish(completed) }
        }
        return controller
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // Nothing to update — see type doc.
    }
}

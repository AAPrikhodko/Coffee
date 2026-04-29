import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Resizes/compresses user-picked images for upload.
///
/// Single responsibility: take a `UIImage` (or its raw `Data`),
/// produce JPEG bytes that respect the agreed wire-format constraints
/// — long edge ≤ 1080 px, JPEG quality 0.8. Everything else
/// (display name, filename, retry policy) lives in the caller.
///
/// Why a struct, not a global function
/// -----------------------------------
///
/// Tests want to assert "processor received this UIImage and emitted
/// data that decodes back into something with bounded dimensions".
/// A struct gives us a clean seam without forcing every call site to
/// import a free function from a top-level file. It also reads
/// naturally at the call site (`processor.encodeJPEG(uiImage:)`).
///
/// The processor is pure: no state, no IO. It's `Sendable` because
/// it has no mutable storage — instances can be shared across actor
/// boundaries.
public struct PhotoProcessor: Sendable {

    /// Maximum dimension (width *or* height, whichever is larger) in
    /// the resized output. 1080 px is the "iPhone screen-fitted"
    /// sweet spot — it survives a Retina full-screen viewer at 3x
    /// without visible softness, while keeping a typical food photo
    /// well under 500 KB after JPEG compression.
    public static let longEdgePixels: CGFloat = 1080

    /// JPEG compression quality. 0.8 is the empirical sweet spot for
    /// photographic content: visually lossless to the average user,
    /// ~3-5x smaller than 1.0 with no visible blocking on coffee
    /// shots.
    public static let jpegQuality: CGFloat = 0.8

    /// Hard size ceiling enforced before upload. Storage rules will
    /// reject anything larger; we mirror the limit client-side so
    /// the user gets a predictable error before the network call.
    /// 5 MB is a generous headroom — a 1080 px q=0.8 JPEG of a
    /// detailed scene rarely exceeds 600 KB.
    public static let maxJPEGBytes: Int = 5 * 1024 * 1024

    public init() {}

    #if canImport(UIKit)

    /// Encodes a `UIImage` for upload: rotates to the natural
    /// orientation, resizes so the long edge ≤ `longEdgePixels`,
    /// JPEG-compresses at `jpegQuality`. Returns `nil` only if the
    /// image graphics context fails to render — practically impossible
    /// on a real device, but the path is non-throwing for ease of
    /// composition with `Task` results.
    ///
    /// Why we resize even when the source is already small: the
    /// `UIImagePickerController` flow can hand us a 4032×3024 HEIC
    /// from the camera and the `PhotosPicker` flow can hand us a
    /// pre-edited 12000×8000 RAW export. We don't want either path
    /// to send 30 MB to Storage.
    public func encodeJPEG(uiImage: UIImage) -> Data? {
        let resized = Self.resizedRespectingOrientation(
            uiImage,
            longEdge: Self.longEdgePixels
        )
        return resized.jpegData(compressionQuality: Self.jpegQuality)
    }

    /// Convenience for the camera path, which delivers `UIImage`
    /// directly. Library path goes through `PhotosPicker` →
    /// `UIImage(data:)` first. Both end up here.
    public func encodeJPEG(_ image: UIImage) -> Data? {
        encodeJPEG(uiImage: image)
    }

    /// Resamples the image so its long edge sits at `longEdge`. If
    /// the source is already smaller, returns it unchanged — there's
    /// no point upscaling. Uses `UIGraphicsImageRenderer` so the
    /// output respects the device's natural orientation (avoiding
    /// the classic "sideways photo" bug from raw CGContext draws).
    private static func resizedRespectingOrientation(
        _ image: UIImage,
        longEdge: CGFloat
    ) -> UIImage {
        let size = image.size
        let maxDimension = max(size.width, size.height)
        guard maxDimension > longEdge else { return image }

        let scale = longEdge / maxDimension
        let target = CGSize(
            width: floor(size.width * scale),
            height: floor(size.height * scale)
        )
        let format = UIGraphicsImageRendererFormat.default()
        // Always render at 1x — `image.scale` is a screen concept and
        // would inflate the output's pixel count unnecessarily.
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
    #endif
}

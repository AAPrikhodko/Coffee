#if canImport(UIKit)
import SwiftUI
import UIKit

/// Camera-only wrapper around `UIImagePickerController`.
///
/// SwiftUI's `PhotosPicker` is the right tool for the photo library
/// — it handles permission prompts and limited-library access for
/// us. It does *not* drive the camera, however; for a "Take photo"
/// flow we still need `UIImagePickerController` with
/// `sourceType = .camera`. Wrapping it here lets the AddRecord
/// section present it as a full-screen cover without leaking UIKit
/// vocabulary into the view body.
///
/// The wrapper is deliberately camera-only — there's no
/// `sourceType` parameter — so any future "library" path goes
/// through `PhotosPicker` instead of duplicating routing logic
/// here.
struct CameraPicker: UIViewControllerRepresentable {

    /// Called once with the picked image. The host view dismisses
    /// the cover and forwards to the view model.
    let onPick: (UIImage) -> Void

    /// Called when the user cancels. Lets the host dismiss without
    /// pretending a photo was picked.
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        // Allow basic crop-after-capture so the user can frame the
        // shot without leaving the flow. The processor downstream
        // resizes/compresses regardless.
        picker.allowsEditing = true
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPick: (UIImage) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            // Prefer the user's edited image when crop was used,
            // fall back to the original capture.
            let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
            if let image {
                onPick(image)
            } else {
                onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }
    }
}
#endif

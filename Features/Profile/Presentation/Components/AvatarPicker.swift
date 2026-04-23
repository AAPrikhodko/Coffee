import SwiftUI
import PhotosUI

/// Circular avatar slot that doubles as a `PhotosPicker` trigger.
///
/// Shows, in priority order:
/// 1. The user-picked image (from `imageData`).
/// 2. Their initials on a tinted circle (fallback).
///
/// A small camera badge overlays the bottom-right corner to communicate
/// tappability without making the whole circle an obvious button.
struct AvatarPicker: View {

    @Binding var imageData: Data?
    let initials: String

    @State private var selectedItem: PhotosPickerItem?

    var body: some View {
        PhotosPicker(
            selection: $selectedItem,
            matching: .images,
            photoLibrary: .shared()
        ) {
            ZStack(alignment: .bottomTrailing) {
                avatarCircle
                cameraBadge
            }
            .frame(width: 112, height: 112)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("profile.avatar.tapToChoose")
        .onChange(of: selectedItem) { _, newValue in
            guard let newValue else { return }
            Task { await loadImageData(from: newValue) }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var avatarCircle: some View {
        Circle()
            .fill(Color.app.surfaceRaised)
            .overlay(
                Circle().stroke(Color.app.borderSubtle, lineWidth: 1)
            )
            .overlay {
                if let imageData, let uiImage = UIImage(data: imageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 112, height: 112)
                        .clipShape(Circle())
                } else {
                    Text(initials.isEmpty ? "·" : initials)
                        .font(.app.title1)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
    }

    private var cameraBadge: some View {
        Circle()
            .fill(Color.app.brandPrimary)
            .frame(width: 36, height: 36)
            .overlay(
                Image(app: .camera)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.app.textOnBrand)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)
            .offset(x: 4, y: 4)
    }

    // MARK: - Actions

    private func loadImageData(from item: PhotosPickerItem) async {
        do {
            if let data = try await item.loadTransferable(type: Data.self) {
                // Downscale on the main thread is fine for a single avatar;
                // anything larger than ~600px on the longest side gets
                // resized to keep memory and future upload cost reasonable.
                if let downsized = Self.downsized(data, maxDimension: 600) {
                    imageData = downsized
                } else {
                    imageData = data
                }
            }
        } catch {
            // Picker failures are rare and non-actionable; silently reset
            // the selection so the user can re-try without a stale state.
            selectedItem = nil
        }
    }

    // MARK: - Helpers

    private static func downsized(_ data: Data, maxDimension: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        guard longest > maxDimension else { return data }
        let scale = maxDimension / longest
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
        return resized.jpegData(compressionQuality: 0.85)
    }
}

#if DEBUG
#Preview {
    @Previewable @State var data: Data? = nil
    return AvatarPicker(imageData: $data, initials: "AK")
        .padding()
        .background(Color.app.background)
}
#endif

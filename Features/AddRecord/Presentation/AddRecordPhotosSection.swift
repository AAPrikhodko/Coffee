import SwiftUI
import PhotosUI
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

/// "Photos" section of the AddRecord form. Lives in its own file so
/// the parent view stays readable — the photos flow has more moving
/// parts than the other sections (camera + library + paywall +
/// thumbnails + processor encoding).
///
/// Layout
/// ------
///
/// A horizontally-scrolling row of square thumbnails. The leading
/// tile is the "+" add button; subsequent tiles render the actual
/// JPEGs the user has picked, each with a small "×" overlay for
/// quick removal. The section header carries the same `n/N`
/// counter pattern we use for custom drinks/sizes/places (C35).
///
/// Tap on `+`
/// ----------
///
/// We always go through `viewModel.requestAddPhoto()` first. At the
/// limit, that populates `paywallBlock` and the parent view's
/// shared paywall sheet binding takes over. Below the limit, we
/// pop a small "source" confirmation dialog: camera vs library.
/// The two paths then converge through `addProcessedPhoto(_:)`.
///
/// Why not a single PhotosPicker?
///
/// `PhotosPicker` doesn't open the camera — for a coffee-tracker
/// app, "snap the cup right now" is a hot path, so we offer both
/// sources side by side. The action sheet keeps the form's `+`
/// affordance simple (one tap, one sheet) and lets us reuse the
/// same paywall fallback regardless of source.
struct AddRecordPhotosSection: View {

    @Bindable var viewModel: AddRecordViewModel

    /// Source-picker confirmation dialog. Driven from the `+` button.
    @State private var isSourceDialogPresented: Bool = false

    private enum Source { case camera, library }

    /// Set when the user picks a source; the picker only opens after
    /// `confirmationDialog` has fully dismissed. Presenting from the
    /// button action itself races the dialog teardown and iOS drops
    /// the new modal — the camera "didn't open on the first tap".
    @State private var pendingSource: Source?

    /// Camera access was denied earlier; offer a way to Settings
    /// instead of opening a black viewfinder.
    @State private var isCameraDeniedAlertPresented: Bool = false

    /// Camera fullScreenCover trigger. Camera picker is full-screen
    /// (matches iOS conventions) so the user has the whole viewport
    /// to compose the shot.
    @State private var isCameraPresented: Bool = false

    /// `PhotosPicker` selection state. SwiftUI hands us the items
    /// async; we load each one's bytes, run them through the
    /// processor, then forward to the view model.
    @State private var pickerSelection: [PhotosPickerItem] = []

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppSpacing.sm) {
                    addTile
                    ForEach(viewModel.draftPhotos) { photo in
                        thumbnail(photo)
                    }
                }
                .padding(.vertical, AppSpacing.xs)
            }
            .listRowInsets(EdgeInsets(
                top: AppSpacing.xs,
                leading: AppSpacing.md,
                bottom: AppSpacing.xs,
                trailing: AppSpacing.md
            ))
        } header: {
            HStack {
                Text("addRecord.section.photos")
                Spacer()
                photoSectionCounter
            }
        }
        .confirmationDialog(
            "addRecord.photos.sourceTitle",
            isPresented: $isSourceDialogPresented,
            titleVisibility: .visible
        ) {
            // Camera is hidden on simulators (no `.camera` source type),
            // so we guard it explicitly to avoid a dead-action button.
            #if canImport(UIKit)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("addRecord.photos.source.camera") {
                    pendingSource = .camera
                }
            }
            #endif
            Button("addRecord.photos.source.library") {
                pendingSource = .library
            }
            Button("addRecord.photos.source.cancel", role: .cancel) {}
        }
        .onChange(of: isSourceDialogPresented) { _, isPresented in
            guard !isPresented, let source = pendingSource else { return }
            pendingSource = nil
            Task { @MainActor in
                // One run loop isn't always enough for the action-sheet
                // dismissal animation to finish before another modal.
                try? await Task.sleep(for: .milliseconds(200))
                switch source {
                case .library:
                    isPhotosPickerPresented = true
                case .camera:
                    await presentCamera()
                }
            }
        }
        .alert("addRecord.photos.cameraDenied.title", isPresented: $isCameraDeniedAlertPresented) {
            Button("addRecord.photos.cameraDenied.openSettings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("addRecord.photos.cameraDenied.message")
        }
        .photosPicker(
            isPresented: $isPhotosPickerPresented,
            selection: $pickerSelection,
            maxSelectionCount: max(1, viewModel.photoLimit - viewModel.draftPhotos.count),
            matching: .images,
            preferredItemEncoding: .compatible
        )
        #if canImport(UIKit)
        .fullScreenCover(isPresented: $isCameraPresented) {
            CameraPicker(
                onPick: { uiImage in
                    isCameraPresented = false
                    addProcessedPhoto(uiImage)
                },
                onCancel: { isCameraPresented = false }
            )
            .ignoresSafeArea()
        }
        #endif
        .onChange(of: pickerSelection) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task { await loadPickerSelection(newItems) }
        }
    }

    /// Asks for access before presenting, so the system prompt doesn't
    /// land on top of a viewfinder that has already opened.
    @MainActor
    private func presentCamera() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isCameraPresented = true
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) {
                isCameraPresented = true
            }
        case .denied, .restricted:
            isCameraDeniedAlertPresented = true
        @unknown default:
            isCameraPresented = true
        }
    }

    // MARK: - Section header counter

    @ViewBuilder
    private var photoSectionCounter: some View {
        let count = viewModel.draftPhotos.count
        let limit = viewModel.photoLimit
        // Mirrors `AddRecordPickers.customSectionCounter` (C35) —
        // hidden on count == 0, lock-icon at the limit, brand
        // colour when locked.
        if count >= 1 {
            HStack(spacing: AppSpacing.xxs) {
                Text(verbatim: "\(count)/\(limit)")
                    .monospacedDigit()
                if count >= limit && !viewModel.isPremium {
                    Image(systemName: "lock.fill")
                        .imageScale(.small)
                }
            }
            .font(.app.caption2.weight(.medium))
            .foregroundStyle(
                count >= limit && !viewModel.isPremium
                    ? Color.app.brandPrimary
                    : Color.app.textTertiary
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                count >= limit && !viewModel.isPremium
                    ? Text("addRecord.section.counter.locked \(count) \(limit)")
                    : Text("addRecord.section.counter \(count) \(limit)")
            )
        }
    }

    // MARK: - Add tile

    private var addTile: some View {
        Button {
            // Gate first — at the cap, the VM populates
            // `paywallBlock` and the source dialog never opens.
            // The parent view binds its own paywall sheet to the
            // same field.
            if viewModel.requestAddPhoto() {
                isSourceDialogPresented = true
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.app.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                Color.app.borderSubtle,
                                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                            )
                    )
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.app.brandPrimary)
            }
            .frame(width: 80, height: 80)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("addRecord.photos.add")
        .accessibilityIdentifier("addRecord.photos.add")
        .disabled(viewModel.isSubmitting)
    }

    // MARK: - Thumbnail

    @ViewBuilder
    private func thumbnail(_ photo: DraftPhoto) -> some View {
        ZStack(alignment: .topTrailing) {
            switch photo.source {
            case .local(let jpegData):
                localThumbnail(jpegData)
            case .remote(let url):
                // Already in Storage, so it arrives over the network
                // like any other remote image. `AsyncImage` caches per
                // URL, so scrolling the strip does not refetch.
                AsyncImage(url: url) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    fallbackTile.overlay(ProgressView())
                }
                .frame(width: 80, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button {
                viewModel.removeDraftPhoto(id: photo.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white, Color.black.opacity(0.55))
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel("addRecord.photos.remove")
            .accessibilityIdentifier("addRecord.photos.remove.\(photo.id.uuidString)")
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func localThumbnail(_ jpegData: Data) -> some View {
        #if canImport(UIKit)
        if let image = uiImage(from: jpegData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 80, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            fallbackTile
        }
        #else
        fallbackTile
        #endif
    }

    private var fallbackTile: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.app.surfaceRaised)
            .frame(width: 80, height: 80)
            .overlay(
                Image(systemName: "photo")
                    .foregroundStyle(Color.app.textTertiary)
            )
    }

    // MARK: - PhotosPicker plumbing

    /// Drives `.photosPicker(isPresented:)`. The dialog action sets
    /// this true; the picker's binding clears it on dismiss.
    @State private var isPhotosPickerPresented: Bool = false

    /// Convert `PhotosPickerItem`s into encoded JPEG payloads and
    /// hand them to the view model. Runs on the parent task so we
    /// can `await` `loadTransferable` without blocking the picker
    /// dismissal animation.
    private func loadPickerSelection(_ items: [PhotosPickerItem]) async {
        // Snapshot then clear so an immediate re-pick doesn't double-
        // fire the same items.
        pickerSelection = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            #if canImport(UIKit)
            guard let image = UIImage(data: data) else { continue }
            addProcessedPhoto(image)
            #endif
        }
    }

    // MARK: - Processor pipeline

    /// Resize → JPEG → hand to the view model. Used by both camera
    /// and library paths.
    private func addProcessedPhoto(_ uiImageInstance: Any) {
        #if canImport(UIKit)
        guard let uiImage = uiImageInstance as? UIImage else { return }
        guard let jpegData = PhotoProcessor().encodeJPEG(uiImage: uiImage) else { return }
        // Defense-in-depth: client cap mirrors the Storage rule. A
        // Live impl with a misbehaving processor still won't drown
        // the user's network with multi-MB blobs.
        guard jpegData.count <= PhotoProcessor.maxJPEGBytes else { return }
        viewModel.addDraftPhoto(jpegData: jpegData)
        #endif
    }

    /// Renders draft thumbnails. We avoid `Image(data:)` (no such
    /// initializer in SwiftUI) and round-trip through `UIImage` —
    /// the bytes are already in memory so this is essentially free.
    private func uiImage(from data: Data) -> UIImage? {
        #if canImport(UIKit)
        return UIImage(data: data)
        #else
        return nil
        #endif
    }
}


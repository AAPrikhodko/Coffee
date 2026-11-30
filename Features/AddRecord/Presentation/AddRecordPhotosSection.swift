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
/// Below the limit `+` is a `Menu` (camera / library). At the limit it
/// is a plain button that calls `viewModel.requestAddPhoto()`, which
/// populates `paywallBlock` for the parent's paywall sheet — or, when
/// there is nothing to buy (`offersUpgrade == false`), it is hidden. A menu
/// rather than a `confirmationDialog`: the dialog is itself a modal,
/// and presenting the camera while it was still dismissing got dropped
/// by iOS — the camera only opened on the second tap. The two paths
/// converge through `encodeJPEG(_:)`.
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

    /// Drives the camera cover, which the parent hosts at the root of
    /// the wizard: a full-screen cover attached to a `Form` row is not
    /// reliably presented.
    @Binding var isCameraPresented: Bool

    /// Camera access was denied earlier; offer a way to Settings
    /// instead of opening a black viewfinder.
    @State private var isCameraDeniedAlertPresented: Bool = false

    /// `PhotosPicker` selection state. SwiftUI hands us the items
    /// async; we load each one's bytes, run them through the
    /// processor, then forward to the view model.
    @State private var pickerSelection: [PhotosPickerItem] = []

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppSpacing.sm) {
                    if viewModel.canAddPhoto || viewModel.offersUpgrade {
                        addTile
                    }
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
        let isLocked = count >= limit && viewModel.offersUpgrade
        // Mirrors `AddRecordPickers.customSectionCounter` (C35) —
        // hidden on count == 0, lock-icon at the limit, brand
        // colour when locked.
        if count >= 1 {
            HStack(spacing: AppSpacing.xxs) {
                Text(verbatim: "\(count)/\(limit)")
                    .monospacedDigit()
                if isLocked {
                    Image(systemName: "lock.fill")
                        .imageScale(.small)
                }
            }
            .font(.app.caption2.weight(.medium))
            .foregroundStyle(
                isLocked
                    ? Color.app.brandPrimary
                    : Color.app.textTertiary
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                isLocked
                    ? Text("addRecord.section.counter.locked \(count) \(limit)")
                    : Text("addRecord.section.counter \(count) \(limit)")
            )
        }
    }

    // MARK: - Add tile

    @ViewBuilder
    private var addTile: some View {
        Group {
            if viewModel.canAddPhoto {
                Menu {
                    // Hidden on simulators (no `.camera` source type).
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("addRecord.photos.source.camera", systemImage: "camera") {
                            Task { await presentCamera() }
                        }
                    }
                    Button("addRecord.photos.source.library", systemImage: "photo.on.rectangle") {
                        isPhotosPickerPresented = true
                    }
                } label: {
                    addTileLabel
                }
            } else {
                Button {
                    _ = viewModel.requestAddPhoto()
                } label: {
                    addTileLabel
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("addRecord.photos.add")
        .accessibilityIdentifier("addRecord.photos.add")
        .disabled(viewModel.isSubmitting)
    }

    private var addTileLabel: some View {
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
            guard let image = UIImage(data: data),
                  let jpeg = Self.encodeJPEG(image) else { continue }
            viewModel.addDraftPhoto(jpegData: jpeg)
            #endif
        }
    }

    // MARK: - Processor pipeline

    /// Resize → JPEG. Used by both camera and library paths; `nil`
    /// drops the photo.
    static func encodeJPEG(_ uiImage: UIImage) -> Data? {
        guard let jpegData = PhotoProcessor().encodeJPEG(uiImage: uiImage) else { return nil }
        // Defense-in-depth: client cap mirrors the Storage rule. A
        // Live impl with a misbehaving processor still won't drown
        // the user's network with multi-MB blobs.
        guard jpegData.count <= PhotoProcessor.maxJPEGBytes else { return nil }
        return jpegData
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


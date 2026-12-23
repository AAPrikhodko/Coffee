import PhotosUI
import SwiftUI

/// What stands on the cup card.
enum ShareCupPicture: Hashable {
    /// The photo from the record.
    case record
    /// One from the gallery, only for this card.
    case other
    /// A photo that comes with the app, by asset name.
    case ready(String)
    case drawing

    /// Photos of this drink in the asset catalog: `DrinkPhotos/latte-1`…
    static func ready(for artwork: DrinkArtwork) -> [ShareCupPicture] {
        (1...6).map { "DrinkPhotos/\(artwork.rawValue)-\($0)" }
            .filter { UIImage(named: $0) != nil }
            .map { .ready($0) }
    }
}

/// The pictures to choose from, as they look.
struct ShareCupPicturePicker: View {

    let artwork: DrinkArtwork
    let recordPhoto: UIImage?
    let selection: ShareCupPicture
    let onSelect: (ShareCupPicture) -> Void
    let onPick: (PhotosPickerItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: AppSpacing.sm), count: 3), spacing: AppSpacing.md) {
                    if let recordPhoto {
                        tile(.record, "share.cup.picture.record") { Image(uiImage: recordPhoto).resizable().scaledToFill() }
                    }
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        labeled("share.cup.picture.gallery", isSelected: selection == .other) {
                            Image(app: .photo)
                                .font(.title2)
                                .foregroundStyle(Color.app.brandPrimary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color.app.surfaceRaised)
                        }
                    }
                    .buttonStyle(.plain)
                    ForEach(ShareCupPicture.ready(for: artwork), id: \.self) { picture in
                        if case .ready(let name) = picture {
                            tile(picture, "share.cup.picture.ready") { Image(name).resizable().scaledToFill() }
                        }
                    }
                    tile(.drawing, "share.cup.picture.drawing") { DrinkArtworkView(artwork: artwork) }
                }
                .padding(AppSpacing.lg)
            }
            .background(Color.app.sheetBackgroundSecondary)
            .navigationTitle("share.cup.picture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("common.cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            onPick(item)
            dismiss()
        }
    }

    private func tile(
        _ picture: ShareCupPicture, _ title: LocalizedStringKey, @ViewBuilder content: () -> some View
    ) -> some View {
        Button {
            onSelect(picture)
            dismiss()
        } label: {
            labeled(title, isSelected: selection == picture, content: content)
        }
        .buttonStyle(.plain)
    }

    private func labeled(
        _ title: LocalizedStringKey, isSelected: Bool, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(spacing: AppSpacing.xs) {
            Color.clear
                .aspectRatio(0.8, contentMode: .fit)
                .overlay { content() }
                .clipShape(AppShape.md)
                .overlay(AppShape.md.stroke(isSelected ? Color.app.brandPrimary : Color.app.borderSubtle, lineWidth: isSelected ? 3 : 0.5))
            Text(title)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

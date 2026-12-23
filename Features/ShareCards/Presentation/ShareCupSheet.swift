import ImageIO
import PhotosUI
import SwiftUI

struct ShareCupSheet: View {

    let card: ShareCupCard
    /// The record's photo, if it has one.
    let photoURL: URL?

    @State private var options: ShareCupCard.Options
    /// Only for the card: the note in the diary stays as it is.
    @State private var note: String
    @State private var theme = ShareCardTheme.dark
    @State private var picture: ShareCupPicture
    @State private var recordPhoto: UIImage?
    @State private var otherPhoto: UIImage?
    @State private var isLoadingPhoto = false
    @State private var hasPhotoFailed = false
    @State private var isChoosingPicture = false
    @State private var personPhoto: UIImage?
    @Environment(\.shareCardSource) private var source

    /// Below this a picked photo looks soft on the card.
    private static let sharpPixels: CGFloat = 900

    init(card: ShareCupCard, photoURL: URL? = nil) {
        self.card = card
        self.photoURL = photoURL
        _note = State(initialValue: ShareCupCard.startingNote(card.note))
        _options = State(initialValue: card.startingOptions)
        _picture = State(initialValue: photoURL == nil ? .drawing : .record)
        _recordPhoto = State(initialValue: photoURL.flatMap(AvatarImageCache.recordPhotos.cachedImage))
    }

    var body: some View {
        ShareCardSheet(kind: .cup, isReady: !isLoadingPhoto) {
            ShareCupCardView(
                card: card.with(note: note).showing(options),
                photo: photo.map(Image.init(uiImage:)),
                isPhotoPending: picture == .record,
                signature: options.name ? signature : nil,
                theme: theme
            )
        } overlay: {
            pictureButton
        } controls: {
            VStack(spacing: AppSpacing.md) {
                if hasPhotoFailed {
                    caption("share.cup.picture.failed")
                } else if picture == .other, let otherPhoto, min(otherPhoto.size.width, otherPhoto.size.height) < Self.sharpPixels {
                    caption("share.cup.picture.small")
                }
                ShareCardThemePicker(theme: $theme)
                ShareCardSwitches(rows: switches)
            }
        }
        .task { await loadRecordPhoto() }
        .task {
            guard let url = source.personPhotoURL else { return }
            personPhoto = try? await AvatarImageCache.shared.image(for: url)
        }
        .sheet(isPresented: $isChoosingPicture) {
            ShareCupPicturePicker(
                artwork: card.artwork,
                recordPhoto: recordPhoto,
                selection: picture,
                onSelect: { picture = $0; hasPhotoFailed = false },
                onPick: { item in Task { await use(item) } }
            )
        }
        .analyticsScreen(.shareCup)
    }

    private var signature: ShareCardFooter.Signature? {
        source.personName.map { .init(name: $0, photo: personPhoto.map(Image.init(uiImage:))) }
    }

    private var photo: UIImage? {
        switch picture {
        case .record: recordPhoto
        case .other: otherPhoto
        case .ready(let name): UIImage(named: name)
        case .drawing: nil
        }
    }

    // MARK: - Controls

    /// On the picture it changes, in its top corner.
    private var pictureButton: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            if isLoadingPhoto {
                ProgressView()
                    .tint(theme.gold)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Button { isChoosingPicture = true } label: {
                    Image(app: .photo)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.5), in: Circle())
                        .padding(5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("share.cup.picture"))
                .accessibilityIdentifier("share.cup.picture")
                .padding(.top, 44 * ShareCardStyle.previewScale)
                .padding(.trailing, ShareCardStyle.margin * ShareCardStyle.previewScale)
            }
        }
    }

    private func caption(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.app.footnote)
            .foregroundStyle(Color.app.textSecondary)
            .multilineTextAlignment(.center)
    }

    private var switches: [ShareCardSwitches.Row] {
        var rows: [ShareCardSwitches.Row] = [
            .init(
                id: "note", title: "share.cup.show.note", isOn: $options.note,
                text: limitedNote, placeholder: "share.cup.note.placeholder"
            ),
        ]
        func add(_ isAvailable: Bool, _ id: String, _ title: LocalizedStringKey, _ isOn: Binding<Bool>) {
            if isAvailable { rows.append(.init(id: id, title: title, isOn: isOn)) }
        }
        if let highlight = card.highlight { add(true, "highlight", highlight.title, $options.highlight) }
        add(card.rating != nil, "rating", "share.cup.show.rating", $options.rating)
        add(card.priceText != nil, "price", "share.cup.show.price", $options.price)
        add(card.placeName != nil, "placeName", "share.cup.show.placeName", $options.placeName)
        add(card.dateText != nil, "date", "share.cup.show.date", $options.date)
        add(card.cupNumber != nil, "cupNumber", "share.cup.show.number", $options.cupNumber)
        add(source.personName != nil, "name", "share.map.name", $options.name)
        return rows
    }

    private var limitedNote: Binding<String> {
        Binding(get: { note }, set: { note = String($0.prefix(ShareCupCard.noteLimit)) })
    }

    // MARK: - Photos

    private func loadRecordPhoto() async {
        guard let photoURL, recordPhoto == nil, !isLoadingPhoto else { return }
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }
        recordPhoto = try? await AvatarImageCache.recordPhotos.image(for: photoURL)
        if recordPhoto == nil, !Task.isCancelled {
            picture = .drawing
            hasPhotoFailed = true
        }
    }

    private func use(_ item: PhotosPickerItem) async {
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }
        if let data = try? await item.loadTransferable(type: Data.self), let image = Self.downsampled(data) {
            otherPhoto = image
            picture = .other
            hasPhotoFailed = false
        } else {
            hasPhotoFailed = true
        }
    }

    /// A gallery photo can be 48 megapixels; the card needs a fraction.
    /// The thumbnail call also turns the photo upright.
    static func downsampled(_ data: Data, maxPixels: Int = 2200) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }
}

import SwiftUI

/// The diary behind the share cards. Set once for all tabs: a record
/// sheet is opened from many places that only know their own records,
/// and a card needs the whole list for "cup no. 148" and "New city".
struct ShareCardSource: Equatable {
    var records: [Record] = []
    var cityIndex = CityIndex.empty
    var personName: String?
    var personPhotoURL: URL?

    func signature(photo: UIImage?) -> ShareCardFooter.Signature? {
        personName.map { .init(name: $0, photo: photo.map(Image.init(uiImage:))) }
    }

    func loadPersonPhoto() async -> UIImage? {
        guard let personPhotoURL else { return nil }
        return try? await AvatarImageCache.shared.image(for: personPhotoURL)
    }
}

extension EnvironmentValues {
    @Entry var shareCardSource = ShareCardSource()
}

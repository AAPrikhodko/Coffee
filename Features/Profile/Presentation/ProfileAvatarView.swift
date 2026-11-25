import SwiftUI

/// Round profile photo with an initials fallback, shared by the Home
/// header, Settings and Account. Reads through `AvatarImageCache`, so a
/// photo seen once shows instantly afterwards, offline included.
struct ProfileAvatarView: View {

    let url: URL?
    let initials: String
    let size: CGFloat
    private let cache: AvatarImageCache

    @State private var image: UIImage?

    init(
        url: URL?,
        initials: String,
        size: CGFloat,
        cache: AvatarImageCache = .shared
    ) {
        self.url = url
        self.initials = initials
        self.size = size
        self.cache = cache
        _image = State(initialValue: url.flatMap { cache.cachedImage(for: $0) })
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                initialsDisc
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            image = cache.cachedImage(for: url)
            if image == nil {
                image = try? await cache.image(for: url)
            }
        }
        .accessibilityHidden(true)
    }

    private var initialsDisc: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.12))
            Text(initials.isEmpty ? "☕" : initials)
                .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                .foregroundStyle(Color.app.brandPrimary)
                .minimumScaleFactor(0.5)
        }
    }
}

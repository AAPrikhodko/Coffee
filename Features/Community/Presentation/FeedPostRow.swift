import SwiftUI

/// One feed line: avatar, "Andrei P. 🇬🇪", "flat white · Fabrika,
/// Tbilisi · 12:56", photo thumbnail (C138; the feed itself is C141).
///
/// Built on the `ChartsRecordRow` recipe so a post reads like the
/// user's own record rows: `subheadline` medium title, `footnote`
/// secondary subtitle, 32 pt leading circle, `AppSpacing.md` gaps.
struct FeedPostRow: View {

    struct Content: Equatable {
        let avatarURL: URL?
        let initials: String
        let displayName: String
        let countryCode: String?
        /// "flat white · Fabrika, Tbilisi"
        let summary: String
        /// "now", "5 min", "2 h", "14 Dec"; `nil` in the sharing preview.
        let timeText: String?
        let thumbnailURL: URL?
        /// The viewer's own post.
        var isMine: Bool = false
        /// Shown at the trailing edge when above zero (C142).
        var cheersCount: Int = 0
        /// Looked up in `savedPostIDs` to mark the viewer's own saves.
        var postID: String = ""
    }

    let content: Content
    @Environment(\.savedPostIDs) private var savedPostIDs

    private var isSaved: Bool { !content.postID.isEmpty && savedPostIDs.contains(content.postID) }

    var body: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            ProfileAvatarView(url: content.avatarURL, initials: content.initials, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: AppSpacing.xs) {
                    Text(verbatim: titleText)
                        .font(.app.subheadline.weight(.medium))
                        .foregroundStyle(Color.app.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if content.isMine {
                        AppBadge("feed.post.you", tone: .brand)
                            .fixedSize()
                    }
                    Spacer(minLength: AppSpacing.xs)
                    // Time on the name line, like Mail and Messages,
                    // so the second line keeps its room (2026-12-15).
                    if let timeText = content.timeText {
                        Text(verbatim: timeText)
                            .font(.app.footnote)
                            .monospacedDigit()
                            .foregroundStyle(Color.app.textTertiary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                subtitle
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 2026-12-15: the photo column is kept on every row, empty
            // without a photo, so times line up down the list.
            Group {
                if let thumbnailURL = content.thumbnailURL {
                    FeedPhotoThumbnail(url: thumbnailURL)
                } else {
                    Color.clear
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(AppShape.sm)
            .accessibilityHidden(true)
        }
        .padding(.vertical, AppSpacing.xxs)
        .accessibilityElement(children: .combine)
    }

    private var titleText: String {
        guard let code = content.countryCode, !code.isEmpty else { return content.displayName }
        return "\(content.displayName) \(CountryCatalog.flagEmoji(for: code))"
    }

    /// "flat white · Fabrika, Tbilisi · 🔖 3": saves read as one more
    /// fact of the post. In your list: a filled bookmark in the brand
    /// colour; otherwise an outline (2026-12-15).
    private var subtitle: Text {
        let count = isSaved ? max(content.cheersCount, 1) : content.cheersCount
        guard count > 0 else { return Text(verbatim: content.summary) }
        let mark = Text(Image(systemName: isSaved ? "bookmark.fill" : "bookmark"))
        return Text(verbatim: "\(content.summary) · ")
            + (isSaved ? mark.foregroundColor(Color.app.brandPrimary) : mark)
            + Text(verbatim: " \(count)")
    }
}

extension EnvironmentValues {
    /// Post ids in the viewer's "Want to try" list, set by Home from a
    /// live listener so feed rows can mark them.
    @Entry var savedPostIDs: Set<String> = []
}


/// A feed photo from `AvatarImageCache.feedPhotos` (2026-12-16).
/// `AsyncImage` lost loads that scrolling or a re-render cancelled and
/// kept its placeholder until the screen was rebuilt; this loader
/// starts again whenever the row appears, and a photo seen once shows
/// at once afterwards.
struct FeedPhotoThumbnail: View {

    let url: URL
    private let cache: AvatarImageCache

    @State private var image: UIImage?

    init(url: URL, cache: AvatarImageCache = .feedPhotos) {
        self.url = url
        self.cache = cache
        _image = State(initialValue: cache.cachedImage(for: url))
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.app.backgroundSecondary
            }
        }
        .task(id: url) {
            if let cached = cache.cachedImage(for: url) {
                image = cached
                return
            }
            // One retry: a load cut short by scrolling is not a failure.
            for attempt in 0..<2 {
                if let loaded = try? await cache.image(for: url) {
                    image = loaded
                    return
                }
                if Task.isCancelled { return }
                if attempt == 0 { try? await Task.sleep(for: .seconds(1)) }
            }
        }
    }
}

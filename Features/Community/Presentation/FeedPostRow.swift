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
        /// "12:56" or "2 h ago"; `nil` in the sharing preview.
        let timeText: String?
        let thumbnailURL: URL?
        /// The viewer's own post.
        var isMine: Bool = false
        /// Shown at the trailing edge when above zero (C142).
        var cheersCount: Int = 0
    }

    let content: Content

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
                }
                Text(verbatim: subtitleText)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if content.cheersCount > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "hands.clap.fill")
                    Text(verbatim: "\(content.cheersCount)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .font(.app.caption1.weight(.medium))
                .foregroundStyle(Color.app.textSecondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("feed.cheers.a11y \(content.cheersCount)"))
            }

            if let thumbnailURL = content.thumbnailURL {
                AsyncImage(url: thumbnailURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.app.backgroundSecondary
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(AppShape.sm)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, AppSpacing.xxs)
        .accessibilityElement(children: .combine)
    }

    private var titleText: String {
        guard let code = content.countryCode, !code.isEmpty else { return content.displayName }
        return "\(content.displayName) \(CountryCatalog.flagEmoji(for: code))"
    }

    private var subtitleText: String {
        [content.summary, content.timeText].compactMap { $0 }.joined(separator: " · ")
    }
}

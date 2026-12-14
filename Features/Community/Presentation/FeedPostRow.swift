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
    }

    let content: Content

    var body: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            ProfileAvatarView(url: content.avatarURL, initials: content.initials, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: titleText)
                    .font(.app.subheadline.weight(.medium))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(verbatim: subtitleText)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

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

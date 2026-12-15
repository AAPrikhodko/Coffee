import SwiftUI

/// Settings → Feed → Hidden authors (C144): everyone you hid, each
/// with "Show" to bring their posts back. Same card list as "Want to
/// try".
struct HiddenAuthorsView: View {

    let moderation: CommunityModeration

    @State private var authors: [CommunityModeration.HiddenAuthor] = []
    @State private var hasLoaded = false

    var body: some View {
        ScrollView {
            content
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.md)
        }
        .background(Color.app.backgroundSecondary)
        .navigationTitle("settings.feed.hidden.title")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            authors = await moderation.hiddenAuthors()
            hasLoaded = true
        }
    }

    @ViewBuilder
    private var content: some View {
        if !hasLoaded {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
        } else if authors.isEmpty {
            EmptyState(
                "settings.feed.hidden.empty.title",
                description: "settings.feed.hidden.empty.message",
                icon: .people
            )
        } else {
            VStack(spacing: 0) {
                ForEach(Array(authors.enumerated()), id: \.element.id) { index, author in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.app.borderStrong.opacity(0.7))
                            .frame(height: 0.5)
                            .padding(.leading, AppSpacing.md + 32 + AppSpacing.md)
                    }
                    row(author)
                }
            }
            .appCard(padding: 0)
        }
    }

    private func row(_ author: CommunityModeration.HiddenAuthor) -> some View {
        HStack(spacing: AppSpacing.md) {
            let name = author.profile?.displayName
            ProfileAvatarView(
                url: author.profile?.avatarURL,
                initials: name.map(FeedPostPresentation.initials(of:)) ?? "?",
                size: 32
            )
            VStack(alignment: .leading, spacing: 2) {
                if let name {
                    Text(verbatim: [name, (author.profile?.countryCode).map(CountryCatalog.flagEmoji(for:))]
                        .compactMap { $0 }.joined(separator: " "))
                        .font(.app.subheadline.weight(.medium))
                        .foregroundStyle(Color.app.textPrimary)
                } else {
                    Text("settings.feed.hidden.gone")
                        .font(.app.subheadline)
                        .foregroundStyle(Color.app.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("settings.feed.hidden.show") {
                Task {
                    if await moderation.unhide(author.id) {
                        withAnimation { authors.removeAll { $0.id == author.id } }
                    }
                }
            }
            .font(.app.subheadline.weight(.semibold))
            .foregroundStyle(Color.app.brandPrimary)
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
    }
}

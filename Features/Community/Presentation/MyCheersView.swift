import SwiftUI

/// "Want to try" — the cups you saved (2026-12-15). Pushed from Home's
/// window; a row opens the post sheet (café → Apple Maps).
struct MyCheersView: View {

    @Bindable var viewModel: MyCheersViewModel
    let present: (FeedPost, Date) -> FeedPostPresentation
    let onOpenPost: (FeedPost) -> Void

    /// C144: posts of authors the viewer hid never show.
    @Environment(\.hiddenAuthorIDs) private var hiddenAuthorIDs

    private var posts: [FeedPost] { viewModel.posts.filter { !hiddenAuthorIDs.contains($0.author.userID) } }

    var body: some View {
        ScrollView {
            content
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.md)
        }
        .background(Color.app.backgroundSecondary)
        .refreshable { await viewModel.load() }
        .navigationTitle("feed.cheers.button")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .analyticsScreen(.myCheers)
    }

    @ViewBuilder
    private var content: some View {
        if !viewModel.hasLoaded {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
        } else if viewModel.failed {
            EmptyState(
                "feed.list.error.title",
                description: "feed.list.error.message",
                icon: .people
            )
        } else if posts.isEmpty {
            EmptyState(
                "home.top.cheers.empty.title",
                description: "home.top.cheers.empty.message",
                icon: .people
            )
        } else {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Text("home.top.cheers.total \(posts.count)")
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)

                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(spacing: 0) {
                        ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
                            if index > 0 {
                                Rectangle()
                                    .fill(Color.app.borderStrong.opacity(0.7))
                                    .frame(height: 0.5)
                                    .padding(.leading, AppSpacing.md + 32 + AppSpacing.md)
                            }
                            Button {
                                onOpenPost(post)
                            } label: {
                                FeedPostRow(content: present(post, context.date).rowContent)
                                    .padding(.horizontal, AppSpacing.md)
                                    .padding(.vertical, AppSpacing.sm)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .appCard(padding: 0)
                }
            }
        }
    }
}

import SwiftUI

/// "Cheers" — your cheered posts (2026-12-15). Pushed from Home's
/// Cheers window; a row opens the post sheet, which lists who cheered.
struct MyCheersView: View {

    @Bindable var viewModel: MyCheersViewModel
    let present: (FeedPost, Date) -> FeedPostPresentation
    let onOpenPost: (FeedPost) -> Void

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
        } else if viewModel.posts.isEmpty {
            EmptyState(
                "home.top.cheers.empty.title",
                description: "home.top.cheers.empty.message",
                icon: .people
            )
        } else {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Text("home.top.cheers.total \(viewModel.totalCheers)")
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)

                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(spacing: 0) {
                        ForEach(Array(viewModel.posts.enumerated()), id: \.element.id) { index, post in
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

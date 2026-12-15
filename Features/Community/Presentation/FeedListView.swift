import SwiftUI

/// "All posts" (C141): pushed from Home's feed card. One `appCard` of
/// `FeedPostRow`s, pages of 30, pull to refresh, and a "↑ N new" pill
/// instead of inserting posts under the reader's thumb.
struct FeedListView: View {

    @State var viewModel: FeedListViewModel
    let present: (FeedPost, Date) -> FeedPostPresentation
    let onOpenPost: (FeedPost) -> Void

    private let topID = "feed.top"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Color.clear.frame(height: 0).id(topID)
                content
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.vertical, AppSpacing.lg)
            }
            .background(Color.app.backgroundSecondary)
            .refreshable { await viewModel.loadFirstPage() }
            .overlay(alignment: .top) {
                if viewModel.newPostsCount > 0 {
                    newPostsPill {
                        Task {
                            await viewModel.showNewPosts()
                            withAnimation { proxy.scrollTo(topID, anchor: .top) }
                        }
                    }
                    .padding(.top, AppSpacing.sm)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.35), value: viewModel.newPostsCount > 0)
        }
        // Same name as Home's card (2026-12-15), LIVE beside it.
        .navigationTitle("home.feed.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    HStack(spacing: AppSpacing.sm) {
                        Text("home.feed.title")
                            .font(.app.headline)
                            .foregroundStyle(Color.app.textPrimary)
                        if viewModel.posts.first?.isLive(now: context.date) == true {
                            FeedLiveBadge()
                        }
                    }
                }
            }
        }
        .task {
            if !viewModel.hasLoaded { await viewModel.loadFirstPage() }
        }
        .task { await viewModel.observeNewPosts() }
        .analyticsScreen(.communityFeed)
    }

    @ViewBuilder
    private var content: some View {
        if !viewModel.hasLoaded {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 240)
        } else if viewModel.failed {
            EmptyState(
                "feed.list.error.title",
                description: "feed.list.error.message",
                icon: .people,
                actionTitle: "common.retry",
                action: { Task { await viewModel.loadFirstPage() } }
            )
        } else if viewModel.posts.isEmpty {
            EmptyState(
                "home.feed.empty.title",
                description: "home.feed.empty.message",
                icon: .people
            )
        } else {
            // Post ages re-render every 30 s, so "5 min ago" never freezes.
            TimelineView(.periodic(from: .now, by: 30)) { context in
            LazyVStack(spacing: 0) {
                ForEach(Array(viewModel.posts.enumerated()), id: \.element.id) { index, post in
                    if index > 0 { rowDivider }
                    Button {
                        onOpenPost(post)
                    } label: {
                        FeedPostRow(content: present(post, context.date).rowContent)
                            .padding(.horizontal, AppSpacing.md)
                            .padding(.vertical, AppSpacing.sm)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .task { await viewModel.loadMoreIfNeeded(after: post) }
                }
                if viewModel.isLoadingMore {
                    ProgressView().padding(AppSpacing.md)
                }
            }
            .appCard(padding: 0)
            }
        }
    }

    private func newPostsPill(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.xxs) {
                Image(systemName: "arrow.up")
                    .font(.app.caption1.weight(.bold))
                Text("feed.list.newPosts \(viewModel.newPostsLabelCount)")
                    .font(.app.subheadline.weight(.semibold))
            }
            .foregroundStyle(Color.app.textOnBrand)
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs)
            .background(Capsule().fill(Color.app.brandPrimary))
            .appShadow(.soft)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("feed.list.newPosts")
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.app.borderStrong.opacity(0.7))
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 32 + AppSpacing.md)
            .accessibilityHidden(true)
    }
}

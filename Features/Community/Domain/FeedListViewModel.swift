import Foundation
import Observation

/// "All posts" (C141): pages of 30, newest first. New posts never jump
/// into the list while it is being read; they are counted for the
/// "↑ N new" pill, and a tap reloads from the top.
@Observable
@MainActor
public final class FeedListViewModel {

    public static let pageSize = 30
    /// How far the pill looks; more than this reads "20+".
    public static let newPostsWindow = 20

    public private(set) var posts: [FeedPost] = []
    public private(set) var hasLoaded = false
    public private(set) var isLoading = false
    public private(set) var isLoadingMore = false
    public private(set) var hasMore = true
    public private(set) var failed = false
    public private(set) var newPostsCount = 0

    @ObservationIgnored private let service: any FeedService
    @ObservationIgnored private var cursor: FeedCursor?
    @ObservationIgnored private var latest: [FeedPost] = []

    public init(service: any FeedService) {
        self.service = service
    }

    public func loadFirstPage() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await service.page(after: nil, limit: Self.pageSize)
            posts = page.posts
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil
            failed = false
        } catch {
            failed = posts.isEmpty
        }
        hasLoaded = true
        recount()
    }

    /// Called as a row appears; loads the next page near the end.
    public func loadMoreIfNeeded(after post: FeedPost) async {
        guard hasMore, !isLoadingMore, !isLoading, let cursor,
              let index = posts.firstIndex(where: { $0.id == post.id }),
              index >= posts.count - 5
        else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await service.page(after: cursor, limit: Self.pageSize)
            let known = Set(posts.map(\.id))
            posts.append(contentsOf: page.posts.filter { !known.contains($0.id) })
            self.cursor = page.nextCursor
            hasMore = page.nextCursor != nil
        } catch {
            // The next row that appears tries again.
        }
    }

    /// Follows the newest posts for the pill while the screen is open.
    public func observeNewPosts() async {
        for await snapshot in service.latestPostsStream(limit: Self.newPostsWindow) {
            latest = snapshot
            if hasLoaded, posts.isEmpty, !snapshot.isEmpty {
                // Nothing to keep the reader's place in: just show them.
                await loadFirstPage()
            } else {
                recount()
            }
        }
    }

    public func showNewPosts() async {
        await loadFirstPage()
    }

    public var newPostsLabelCount: String {
        newPostsCount >= Self.newPostsWindow ? "\(Self.newPostsWindow)+" : "\(newPostsCount)"
    }

    private func recount() {
        guard let top = posts.first?.createdAt else {
            newPostsCount = 0
            return
        }
        let known = Set(posts.map(\.id))
        newPostsCount = latest.filter { $0.createdAt > top && !known.contains($0.id) }.count
    }
}

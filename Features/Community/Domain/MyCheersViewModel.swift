import Foundation
import Observation

/// Home's "Want to try" window opens this (2026-12-15): the cups you
/// saved from the feed, newest save first. Opening one shows the post,
/// with the café one tap from Apple Maps.
@Observable
@MainActor
public final class MyCheersViewModel {

    public static let postLimit = 100

    public private(set) var entries: [SavedFeedEntry] = []
    public var posts: [FeedPost] { entries.compactMap(\.post) }
    public private(set) var hasLoaded = false
    public private(set) var failed = false

    private let service: any FeedService
    private let userID: String

    public init(service: any FeedService, userID: String) {
        self.service = service
        self.userID = userID
    }


    /// After the post sheet closes: a cup may have been taken off the list.
    public func load() async {
        do {
            entries = try await service.savedPosts(userID: userID, limit: Self.postLimit)
            failed = false
        } catch {
            failed = true
        }
        hasLoaded = true
    }

    /// A post that left the feed: off the list (2026-12-16).
    public func forget(_ entry: SavedFeedEntry) async {
        guard entry.post == nil else { return }
        entries.removeAll { $0.id == entry.id }
        try? await service.removeCheer(entry.id, userID: userID)
    }
}

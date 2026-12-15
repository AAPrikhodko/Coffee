import Foundation
import Observation

/// Home's Cheers window opens this (2026-12-15): your posts that got
/// cheers, newest first. Opening one shows who cheered it.
@Observable
@MainActor
public final class MyCheersViewModel {

    public static let postLimit = 100

    public private(set) var posts: [FeedPost] = []
    public private(set) var hasLoaded = false
    public private(set) var failed = false

    private let service: any FeedService
    private let userID: String

    public init(service: any FeedService, userID: String) {
        self.service = service
        self.userID = userID
    }

    public var totalCheers: Int { posts.reduce(0) { $0 + $1.cheersCount } }

    public func load() async {
        do {
            posts = try await service.posts(by: userID, limit: Self.postLimit)
                .filter { $0.cheersCount > 0 }
            failed = false
        } catch {
            failed = true
        }
        hasLoaded = true
    }
}

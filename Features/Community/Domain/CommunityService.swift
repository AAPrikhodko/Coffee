import Foundation

public enum CommunityError: Error, Equatable, Sendable {
    /// Guests (anonymous sign-in) may read and report, nothing more.
    case accountRequired
    case alreadyReported
    case permissionDenied
    case networkUnavailable
    case unknown(String)
}

/// Membership, public profile, blocks and reports (C137).
public protocol CommunityService: AnyObject, Sendable {

    /// The member's public profile, or `nil` while they are not in the
    /// community. Live: follows joins, leaves and server-side updates.
    func profileStream(for userID: String) -> AsyncStream<CommunityProfile?>

    func loadProfile(for userID: String) async throws -> CommunityProfile?

    /// Creates the public profile: the user agreed to share.
    @discardableResult
    func join(_ request: CommunityJoinRequest) async throws -> CommunityProfile

    /// Name, avatar, country and achievements shown on the public
    /// profile; called when the private profile or achievements change.
    func updateDetails(
        for userID: String,
        displayName: String,
        avatarURL: URL?,
        countryCode: String,
        achievementIDs: [String]
    ) async throws

    /// Deletes the public profile ("Public profile" off in Settings).
    /// Posts are taken down by the backend.
    func leave(_ profile: CommunityProfile) async throws

    /// "Remove my posts from the feed" (C139): stamps `postsClearedAt`;
    /// the backend deletes every post published before it. Membership
    /// and sharing of new records carry on.
    func clearPosts(for userID: String) async throws

    /// 2026-12-16: "Share in the feed" off (`true`) or back on.
    func setSharingPaused(_ paused: Bool, for userID: String) async throws

    func blockedUserIDsStream(for userID: String) -> AsyncStream<Set<String>>
    func block(_ blockedID: String, by userID: String) async throws
    func unblock(_ blockedID: String, by userID: String) async throws

    func report(_ target: CommunityReportTarget, reason: CommunityReportReason, by reporterID: String) async throws
}

/// Reading the feed and cheering (C137).
public protocol FeedService: AnyObject, Sendable {

    /// The newest visible posts, live. Home's LIVE card listens with a
    /// small limit while it is on screen.
    func latestPostsStream(limit: Int) -> AsyncStream<[FeedPost]>

    /// A page of visible posts, newest first, starting after `cursor`.
    func page(after cursor: FeedCursor?, limit: Int) async throws -> FeedPage

    func hasCheered(_ postID: String, userID: String) async throws -> Bool
    func cheer(_ postID: String, userID: String) async throws
    func removeCheer(_ postID: String, userID: String) async throws

    /// Who cheered a post, newest first (C142): the author's view.
    /// People who have since left the community are skipped.
    func cheerers(of postID: String, limit: Int) async throws -> [CommunityProfile]

    /// An author's visible posts, newest first (Home's Cheers window
    /// lists your cheered posts; C143's profile reads them too).
    func posts(by authorID: String, limit: Int) async throws -> [FeedPost]

    /// "Want to try" (2026-12-15): the posts the user saved, newest
    /// save first. 2026-12-16: a post that left the feed (deleted,
    /// removed by its author, hidden) stays as an entry with no post,
    /// so the list says so instead of a cup silently vanishing.
    func savedPosts(userID: String, limit: Int) async throws -> [SavedFeedEntry]

    /// One visible post, or `nil` once it left the feed (2026-12-20:
    /// a push opens the post it is about).
    func post(id: String) async throws -> FeedPost?

    /// The ids of the posts the user has saved; live.
    func savedPostIDsStream(userID: String) -> AsyncStream<Set<String>>
}

/// One line of the "Want to try" list (2026-12-16).
public struct SavedFeedEntry: Equatable, Sendable, Identifiable {
    public let id: String
    /// `nil` once the post has left the feed.
    public let post: FeedPost?

    public init(id: String, post: FeedPost?) {
        self.id = id
        self.post = post
    }
}

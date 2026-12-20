import Foundation

/// In-memory `CommunityService` for previews and tests (C137). Mirrors
/// the rules that matter to callers: guests refused, one report per
/// person per target.
public final class CommunityServiceMock: CommunityService, @unchecked Sendable {

    private let lock = NSLock()
    private var profiles: [String: CommunityProfile]
    private var blocks: [String: Set<String>] = [:]
    private var profileStreams: [String: [UUID: AsyncStream<CommunityProfile?>.Continuation]] = [:]
    private var blockStreams: [String: [UUID: AsyncStream<Set<String>>.Continuation]] = [:]

    /// Users signed in anonymously: joining is refused for them.
    public var guestUserIDs: Set<String> {
        get { lock.withLock { _guestUserIDs } }
        set { lock.withLock { _guestUserIDs = newValue } }
    }
    private var _guestUserIDs: Set<String> = []

    /// When set, every call throws it.
    public var failure: CommunityError? {
        get { lock.withLock { _failure } }
        set { lock.withLock { _failure = newValue } }
    }
    private var _failure: CommunityError?

    public private(set) var reportIDs: [String] = []
    public var now: @Sendable () -> Date = { .now }

    public init(seeded: [CommunityProfile] = []) {
        self.profiles = Dictionary(uniqueKeysWithValues: seeded.map { ($0.userID, $0) })
    }

    // MARK: - Profile

    public func profileStream(for userID: String) -> AsyncStream<CommunityProfile?> {
        AsyncStream { continuation in
            let id = UUID()
            lock.withLock {
                profileStreams[userID, default: [:]][id] = continuation
                continuation.yield(profiles[userID])
            }
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.lock.withLock { self.profileStreams[userID]?[id] = nil }
            }
        }
    }

    public func loadProfile(for userID: String) async throws -> CommunityProfile? {
        try throwIfFailing()
        return lock.withLock { profiles[userID] }
    }

    @discardableResult
    public func join(_ request: CommunityJoinRequest) async throws -> CommunityProfile {
        try throwIfFailing()
        let date = now()
        return try lock.withLock {
            guard !_guestUserIDs.contains(request.userID) else { throw CommunityError.accountRequired }
            let profile = CommunityProfile(
                userID: request.userID,
                displayName: request.displayName,
                avatarURL: request.avatarURL,
                countryCode: request.countryCode,
                achievementIDs: request.achievementIDs,
                joinedAt: date
            )
            profiles[request.userID] = profile
            broadcastProfile(request.userID)
            return profile
        }
    }

    public func updateDetails(
        for userID: String,
        displayName: String,
        avatarURL: URL?,
        countryCode: String,
        achievementIDs: [String]
    ) async throws {
        try throwIfFailing()
        try lock.withLock {
            guard let current = profiles[userID] else { throw CommunityError.permissionDenied }
            profiles[userID] = current.replacing(
                displayName: displayName,
                avatarURL: avatarURL,
                countryCode: countryCode,
                achievementIDs: achievementIDs
            )
            broadcastProfile(userID)
        }
    }

    public func leave(_ profile: CommunityProfile) async throws {
        try throwIfFailing()
        lock.withLock {
            profiles[profile.userID] = nil
            broadcastProfile(profile.userID)
        }
    }

    /// Times `clearPosts` was called per user.
    public private(set) var clearedPostsCount: [String: Int] = [:]

    public func setSharingPaused(_ paused: Bool, for userID: String) async throws {
        try throwIfFailing()
        try lock.withLock {
            guard let p = profiles[userID] else { throw CommunityError.permissionDenied }
            profiles[userID] = p.replacing(sharingPaused: paused)
            broadcastProfile(userID)
        }
    }

    public func clearPosts(for userID: String) async throws {
        try throwIfFailing()
        try lock.withLock {
            guard profiles[userID] != nil else { throw CommunityError.permissionDenied }
            clearedPostsCount[userID, default: 0] += 1
        }
    }

    // MARK: - Blocks

    public func blockedUserIDsStream(for userID: String) -> AsyncStream<Set<String>> {
        AsyncStream { continuation in
            let id = UUID()
            lock.withLock {
                blockStreams[userID, default: [:]][id] = continuation
                continuation.yield(blocks[userID] ?? [])
            }
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.lock.withLock { self.blockStreams[userID]?[id] = nil }
            }
        }
    }

    public func block(_ blockedID: String, by userID: String) async throws {
        try throwIfFailing()
        lock.withLock {
            blocks[userID, default: []].insert(blockedID)
            broadcastBlocks(userID)
        }
    }

    public func unblock(_ blockedID: String, by userID: String) async throws {
        try throwIfFailing()
        lock.withLock {
            blocks[userID, default: []].remove(blockedID)
            broadcastBlocks(userID)
        }
    }

    // MARK: - Reports

    public func report(
        _ target: CommunityReportTarget,
        reason: CommunityReportReason,
        by reporterID: String
    ) async throws {
        try throwIfFailing()
        try lock.withLock {
            guard target.authorID != reporterID else { throw CommunityError.permissionDenied }
            let id = target.reportDocumentID(reporterID: reporterID)
            guard !reportIDs.contains(id) else { throw CommunityError.alreadyReported }
            reportIDs.append(id)
        }
    }

    // MARK: - Private (call with the lock held)

    private func throwIfFailing() throws {
        if let failure { throw failure }
    }

    private func broadcastProfile(_ userID: String) {
        for continuation in profileStreams[userID, default: [:]].values {
            continuation.yield(profiles[userID])
        }
    }

    private func broadcastBlocks(_ userID: String) {
        for continuation in blockStreams[userID, default: [:]].values {
            continuation.yield(blocks[userID] ?? [])
        }
    }
}

/// In-memory `FeedService` for previews and tests (C137).
public final class FeedServiceMock: FeedService, @unchecked Sendable {

    private let lock = NSLock()
    private var posts: [FeedPost]
    private var cheers: [String: Set<String>] = [:]
    private var streams: [UUID: (limit: Int, continuation: AsyncStream<[FeedPost]>.Continuation)] = [:]

    public init(posts: [FeedPost] = []) {
        self.posts = posts
    }

    /// Simulates the backend publishing a post: live listeners update.
    public func publish(_ post: FeedPost) {
        lock.withLock {
            posts.removeAll { $0.id == post.id }
            posts.append(post)
            for stream in streams.values {
                stream.continuation.yield(visible(limit: stream.limit))
            }
        }
    }

    public func latestPostsStream(limit: Int) -> AsyncStream<[FeedPost]> {
        AsyncStream { continuation in
            let id = UUID()
            lock.withLock {
                streams[id] = (limit, continuation)
                continuation.yield(visible(limit: limit))
            }
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.lock.withLock { self.streams[id] = nil }
            }
        }
    }

    public func page(after cursor: FeedCursor?, limit: Int) async throws -> FeedPage {
        lock.withLock {
            var all = visible(limit: .max)
            if let cursor {
                all = all.filter { Self.isOlder($0, than: cursor) }
            }
            let slice = Array(all.prefix(limit))
            let next = slice.count == limit ? slice.last.map(FeedCursor.init(after:)) : nil
            return FeedPage(posts: slice, nextCursor: next)
        }
    }

    public func hasCheered(_ postID: String, userID: String) async throws -> Bool {
        lock.withLock { cheers[postID]?.contains(userID) ?? false }
    }

    public func cheer(_ postID: String, userID: String) async throws {
        try lock.withLock {
            if storedFailNextCheer { storedFailNextCheer = false; throw CommunityError.networkUnavailable }
            _ = cheers[postID, default: []].insert(userID)
            saved[userID, default: []].removeAll { $0 == postID }
            saved[userID, default: []].insert(postID, at: 0)
        }
    }

    public func removeCheer(_ postID: String, userID: String) async throws {
        try lock.withLock {
            if storedFailNextCheer { storedFailNextCheer = false; throw CommunityError.networkUnavailable }
            _ = cheers[postID]?.remove(userID)
            saved[userID]?.removeAll { $0 == postID }
        }
    }

    /// Saved post ids per user, newest first.
    private var saved: [String: [String]] = [:]

    public func savedPosts(userID: String, limit: Int) async throws -> [SavedFeedEntry] {
        lock.withLock {
            let byID = Dictionary(visible(limit: .max).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return Array((saved[userID] ?? []).map { SavedFeedEntry(id: $0, post: byID[$0]) }.prefix(limit))
        }
    }

    public func savedPostIDsStream(userID: String) -> AsyncStream<Set<String>> {
        let ids = lock.withLock { Set(saved[userID] ?? []) }
        return AsyncStream { continuation in
            continuation.yield(ids)
            continuation.finish()
        }
    }

    /// Profiles returned by `cheerers(of:limit:)`, keyed by post id.
    public var cheererProfiles: [String: [CommunityProfile]] {
        get { lock.withLock { storedCheerers } }
        set { lock.withLock { storedCheerers = newValue } }
    }
    private var storedCheerers: [String: [CommunityProfile]] = [:]

    /// Makes the next cheer or take-back fail once.
    public var failNextCheer: Bool {
        get { lock.withLock { storedFailNextCheer } }
        set { lock.withLock { storedFailNextCheer = newValue } }
    }
    private var storedFailNextCheer = false

    public func cheerers(of postID: String, limit: Int) async throws -> [CommunityProfile] {
        lock.withLock { Array((storedCheerers[postID] ?? []).prefix(limit)) }
    }

    public func post(id: String) async throws -> FeedPost? {
        lock.withLock { visible(limit: .max).first { $0.id == id } }
    }

    public func posts(by authorID: String, limit: Int) async throws -> [FeedPost] {
        lock.withLock { Array(visible(limit: .max).filter { $0.author.userID == authorID }.prefix(limit)) }
    }

    // MARK: - Private

    /// Newest first, ties broken by id descending — same order as the
    /// Firestore query.
    private func visible(limit: Int) -> [FeedPost] {
        Array(
            posts
                .filter { $0.status == .visible }
                .sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
                .prefix(limit)
        )
    }

    private static func isOlder(_ post: FeedPost, than cursor: FeedCursor) -> Bool {
        (post.createdAt, post.id) < (cursor.createdAt, cursor.postID)
    }
}

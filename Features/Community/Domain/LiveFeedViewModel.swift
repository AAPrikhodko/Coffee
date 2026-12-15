import Foundation
import Observation

/// The Home card's three newest posts (C141).
///
/// Listens only while the card is on screen (`observe()` runs in the
/// card's `.task`). The first snapshot shows at once; after that a new
/// post slides in at the top and the bottom one leaves, and a burst is
/// revealed one post at a time, at most once per `revealInterval`, so
/// the card never jumps. Edits replace a post in place; a post that is
/// taken down leaves the card.
///
/// C144: posts of hidden authors never show; the listener reads a few
/// more than three so the next posts take their place.
@Observable
@MainActor
public final class LiveFeedViewModel {

    public static let limit = 3
    /// Posts the listener reads, so hidden authors leave no gap.
    public static let listenLimit = 10

    public private(set) var posts: [FeedPost] = []
    public private(set) var hasLoaded = false

    /// Newer posts waiting for their turn, oldest first.
    private(set) var pending: [FeedPost] = []

    /// Authors the viewer hid (C144). A change re-derives the card from
    /// the last snapshot at once, without the slide-in.
    public var hiddenAuthorIDs: Set<String> = [] {
        didSet {
            guard hiddenAuthorIDs != oldValue, hasLoaded else { return }
            pending = []
            posts = Array(visible(lastSnapshot).prefix(Self.limit))
        }
    }

    @ObservationIgnored private var lastSnapshot: [FeedPost] = []

    @ObservationIgnored private let service: any FeedService
    @ObservationIgnored private let revealInterval: Duration
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var revealTask: Task<Void, Never>?

    public init(
        service: any FeedService,
        revealInterval: Duration = .seconds(3),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.service = service
        self.revealInterval = revealInterval
        self.sleep = sleep
    }

    /// The pulsing LIVE dot: only while the newest post is fresh.
    public func isLive(now: Date = .now) -> Bool {
        posts.first?.isLive(now: now) ?? false
    }

    public func observe() async {
        defer {
            revealTask?.cancel()
            revealTask = nil
        }
        for await snapshot in service.latestPostsStream(limit: Self.listenLimit) {
            receive(snapshot)
            startRevealing()
        }
    }

    // MARK: - State changes (internal for tests)

    func receive(_ rawSnapshot: [FeedPost]) {
        lastSnapshot = rawSnapshot
        let snapshot = visible(rawSnapshot)
        guard hasLoaded else {
            posts = Array(snapshot.prefix(Self.limit))
            hasLoaded = true
            return
        }

        let byID = Dictionary(snapshot.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A post missing from the snapshot was either pushed out by
        // newer ones (older than everything in it: keep until a reveal
        // pushes it out here too) or taken down (drop it).
        let oldestInSnapshot = snapshot.count >= Self.limit ? snapshot.last?.createdAt : nil
        func stillThere(_ post: FeedPost) -> FeedPost? {
            if let updated = byID[post.id] { return updated }
            if let oldest = oldestInSnapshot, post.createdAt < oldest { return post }
            return nil
        }
        posts = posts.compactMap(stillThere)
        pending = pending.compactMap(stillThere)

        let known = Set(posts.map(\.id)).union(pending.map(\.id))
        let top = posts.first?.createdAt ?? .distantPast
        let fresh = snapshot
            .filter { !known.contains($0.id) && $0.createdAt > top }
            .sorted { $0.createdAt < $1.createdAt }
        pending.append(contentsOf: fresh)

        // After a take-down, older posts fill the gap at the bottom.
        if posts.count < Self.limit {
            let shown = Set(posts.map(\.id)).union(pending.map(\.id))
            let floor = posts.last?.createdAt ?? .distantFuture
            let backfill = snapshot.filter { !shown.contains($0.id) && $0.createdAt < floor }
            posts.append(contentsOf: backfill.prefix(Self.limit - posts.count))
        }
    }

    private func visible(_ snapshot: [FeedPost]) -> [FeedPost] {
        hiddenAuthorIDs.isEmpty ? snapshot : snapshot.filter { !hiddenAuthorIDs.contains($0.author.userID) }
    }

    /// Moves the oldest waiting post to the top. Returns whether one moved.
    @discardableResult
    func revealNext() -> Bool {
        guard !pending.isEmpty else { return false }
        posts.insert(pending.removeFirst(), at: 0)
        posts = Array(posts.prefix(Self.limit))
        return true
    }

    private func startRevealing() {
        guard revealTask == nil, !pending.isEmpty else { return }
        revealTask = Task { [weak self] in
            while let self, self.revealNext() {
                do { try await self.sleep(self.revealInterval) } catch { break }
            }
            self?.revealTask = nil
        }
    }
}

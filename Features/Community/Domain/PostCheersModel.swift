import Foundation
import Observation

/// Cheers on one post, for the post sheet (C142).
///
/// Someone else's post: a toggle. The tap answers at once (count and
/// state flip before the write lands) and rolls back if the write
/// fails. Only members cheer (the rules ask for a public profile), so
/// a non-member is invited to join and a guest to create an account.
///
/// Your own post: no button, the list of who cheered instead.
@Observable
@MainActor
public final class PostCheersModel {

    public enum Viewer: Equatable, Sendable {
        case member
        case notMember
        case guest
    }

    /// What a tap on the button asks the screen to do.
    public enum TapOutcome: Equatable, Sendable {
        case toggled
        case needsMembership
        case needsAccount
        case ignored
    }

    public static let cheererLimit = 50

    public let post: FeedPost
    public let isMine: Bool
    public private(set) var hasCheered = false
    public private(set) var count: Int
    public private(set) var hasLoaded = false
    public private(set) var cheerers: [CommunityProfile] = []
    public private(set) var isWorking = false
    public private(set) var failed = false

    private let service: any FeedService
    private let userID: String
    private let viewer: () -> Viewer
    private let analytics: any AnalyticsService
    /// One read per sheet, shared by `load()` and an early tap.
    private var loadTask: Task<Void, Never>?

    public init(
        post: FeedPost,
        userID: String,
        service: any FeedService,
        analytics: any AnalyticsService = NoopAnalyticsService(),
        viewer: @escaping () -> Viewer
    ) {
        self.analytics = analytics
        self.post = post
        self.userID = userID
        self.service = service
        self.viewer = viewer
        self.isMine = post.author.userID == userID
        self.count = post.cheersCount
    }

    /// Own post: who cheered. Someone else's: whether I did. Guests
    /// and non-members cannot have cheered, so nothing is read.
    ///
    /// 2026-12-16: the button no longer waits for this. The read goes
    /// to the server and, when the connection is waking up, took
    /// seconds — the button sat disabled until the sheet was reopened.
    public func load() async {
        if loadTask == nil {
            loadTask = Task { await performLoad() }
        }
        await loadTask?.value
    }

    private func performLoad() async {
        defer { hasLoaded = true }
        if isMine {
            cheerers = (try? await service.cheerers(of: post.id, limit: Self.cheererLimit)) ?? []
            return
        }
        guard viewer() == .member else { return }
        hasCheered = (try? await service.hasCheered(post.id, userID: userID)) ?? false
    }

    @discardableResult
    public func tap() async -> TapOutcome {
        guard !isMine, !isWorking else { return .ignored }
        switch viewer() {
        case .guest: return .needsAccount
        case .notMember: return .needsMembership
        case .member: break
        }
        // A tap before the read: act on what the button showed. If the
        // cup turns out to be saved already, that is what was asked.
        let wanted = !hasCheered
        if !hasLoaded {
            isWorking = true
            await load()
            isWorking = false
            if hasCheered == wanted { return .toggled }
        }
        let adding = !hasCheered
        hasCheered = adding
        count = max(0, count + (adding ? 1 : -1))
        failed = false
        isWorking = true
        defer { isWorking = false }
        do {
            if adding {
                try await service.cheer(post.id, userID: userID)
                analytics.log(.cheersGiven)
            } else {
                try await service.removeCheer(post.id, userID: userID)
            }
        } catch {
            hasCheered = !adding
            count = max(0, count + (adding ? -1 : 1))
            failed = true
        }
        return .toggled
    }
}

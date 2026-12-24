import Foundation
import Observation

/// What the public profile shows, taken from the private profile and
/// the unlocked achievements (C138).
public struct CommunityPublicDetails: Equatable, Sendable {
    /// `nil` when the private profile has no usable first name.
    public let displayName: String?
    public let avatarURL: URL?
    public let countryCode: String
    public let achievementIDs: [String]

    public init(displayName: String?, avatarURL: URL?, countryCode: String, achievementIDs: [String]) {
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.countryCode = countryCode
        self.achievementIDs = achievementIDs
    }

    public init(profile: UserProfile, achievements: [Achievement]) {
        self.init(
            displayName: CommunityDisplayName.make(from: profile),
            avatarURL: profile.avatarURL,
            countryCode: profile.countryCode,
            // Sorted so an unrelated reorder never looks like a change.
            achievementIDs: achievements.map(\.id.rawValue).sorted()
        )
    }
}

/// "Share in the feed" for one signed-in account (C138).
///
/// Decided 2026-12-14: ask **once**, then share every new record by
/// default; the standing switch lives in Settings. Silent opt-in is
/// not allowed (GDPR art. 25(2): public visibility needs the person's
/// own action), so membership starts only from `share(_:)`.
///
/// - The question is due for a permanent account that is not a member
///   and has not answered on this device (`needsPrompt`). Guests are
///   never asked; once they link an account they are.
/// - Membership is the server's `publicProfiles/{uid}`, followed live,
///   so another device turning sharing off is reflected here.
@MainActor
@Observable
public final class CommunitySharingCoordinator {

    public enum Failure: Equatable, Sendable {
        /// No first name to show: the account screen asks for one.
        case nameMissing
        case accountRequired
        case network
        case other
    }

    // MARK: - State

    public private(set) var membership: CommunityProfile?
    public private(set) var hasLoadedMembership = false
    public private(set) var isWorking = false
    public var failure: Failure?
    /// Updated by the shell when a guest links an account (same uid).
    public var isPermanentAccount: Bool
    public private(set) var decision: CommunitySharingDecision?

    public let userID: String
    /// C144: "Report" and "Hide author" for the same account.
    public let moderation: CommunityModeration

    private let service: any CommunityService
    private let store: any CommunitySharingDecisionStore
    private let analytics: any AnalyticsService
    private var hasStarted = false

    public init(
        userID: String,
        isPermanentAccount: Bool,
        service: any CommunityService,
        store: any CommunitySharingDecisionStore,
        analytics: any AnalyticsService = NoopAnalyticsService()
    ) {
        self.userID = userID
        self.isPermanentAccount = isPermanentAccount
        self.service = service
        self.store = store
        self.analytics = analytics
        self.decision = store.decision(for: userID)
        self.moderation = CommunityModeration(userID: userID, service: service, analytics: analytics)
    }

    /// For the models the screens build per post (C146).
    public var analyticsService: any AnalyticsService { analytics }

    /// C146a: runs once the profile is created — the moment to offer
    /// "Want to try" pushes. Not on resuming a pause.
    public var onJoined: (@MainActor () async -> Void)?

    // MARK: - Derived

    /// Has a public profile: can save cups, and has posts to remove.
    public var isMember: Bool { membership != nil }

    /// New records go to the feed. 2026-12-16: a member can pause it.
    public var isSharing: Bool { membership.map { !$0.sharingPaused } ?? false }

    /// The one-time question is due. Waits for the first server answer
    /// so a member on a fresh install is not asked again.
    public var needsPrompt: Bool {
        isPermanentAccount && hasLoadedMembership && membership == nil && decision == nil
    }

    // MARK: - Lifecycle

    /// Follows the public profile until the task is cancelled.
    /// Someone's public profile (C143); `nil` when they do not share.
    public func profile(of userID: String) async throws -> CommunityProfile? {
        try await service.loadProfile(for: userID)
    }

    public func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        for await profile in service.profileStream(for: userID) {
            membership = profile
            hasLoadedMembership = true
            if profile != nil, decision == nil {
                remember(.shared)
            }
        }
    }

    // MARK: - Intents

    /// "Share": creates the public profile, or lifts the pause.
    /// Returns `true` on success.
    @discardableResult
    public func share(_ details: CommunityPublicDetails) async -> Bool {
        if let membership, membership.sharingPaused {
            return await setPaused(false)
        }
        guard isPermanentAccount else {
            failure = .accountRequired
            return false
        }
        guard let displayName = details.displayName else {
            failure = .nameMissing
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            membership = try await service.join(CommunityJoinRequest(
                userID: userID,
                displayName: displayName,
                avatarURL: details.avatarURL,
                countryCode: details.countryCode,
                achievementIDs: details.achievementIDs
            ))
            analytics.log(.communityJoined)
            remember(.shared)
            failure = nil
            await onJoined?()
            return true
        } catch {
            failure = Self.failure(for: error)
            return false
        }
    }

    /// Lifts the pause. For a member only: joining shows what goes public
    /// first and is `share(_:)`.
    public func resume() async -> Bool {
        guard membership != nil else { return false }
        return await setPaused(false)
    }

    /// "Not now": never asked again on this device. The LIVE card and
    /// Settings still offer sharing.
    public func decline() {
        remember(.declined)
    }

    /// Settings switch off (2026-12-16): a pause. New records stay
    /// "Only me" until it is back on; the profile and the posts already
    /// out stay — "Remove my posts" takes those down on its own.
    public func stopSharing() async {
        guard membership != nil else { return }
        await setPaused(true)
    }

    @discardableResult
    private func setPaused(_ paused: Bool) async -> Bool {
        guard let membership else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.setSharingPaused(paused, for: userID)
            self.membership = membership.replacing(sharingPaused: paused)
            failure = nil
            return true
        } catch {
            failure = Self.failure(for: error)
            return false
        }
    }

    /// "Remove my posts from the feed": posts go, sharing stays on.
    /// Returns whether the request went through.
    @discardableResult
    public func clearPosts() async -> Bool {
        guard membership != nil else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.clearPosts(for: userID)
            failure = nil
            return true
        } catch {
            failure = Self.failure(for: error)
            return false
        }
    }

    /// Keeps the public profile in step with the private one. No-op for
    /// non-members, and when nothing visible changed.
    public func sync(_ details: CommunityPublicDetails) async {
        guard let membership, let displayName = details.displayName else { return }
        let unchanged = membership.displayName == displayName
            && membership.avatarURL == details.avatarURL
            && membership.countryCode == details.countryCode
            && membership.achievementIDs == details.achievementIDs
        guard !unchanged else { return }
        do {
            try await service.updateDetails(
                for: userID,
                displayName: displayName,
                avatarURL: details.avatarURL,
                countryCode: details.countryCode,
                achievementIDs: details.achievementIDs
            )
        } catch {
            // Best effort: the next change or launch retries.
        }
    }

    // MARK: - Private

    private func remember(_ decision: CommunitySharingDecision) {
        store.record(decision, for: userID)
        self.decision = decision
    }

    private static func failure(for error: Error) -> Failure {
        switch error as? CommunityError {
        case .accountRequired: .accountRequired
        case .networkUnavailable: .network
        default: .other
        }
    }
}

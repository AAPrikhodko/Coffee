import Foundation
import Observation

/// "Report" and "Hide author" (C144) for the signed-in person, guests
/// included (App Review 1.2: anyone who sees the feed can report).
///
/// Hidden authors are a private list, `users/{uid}/blocks`; the feed,
/// the saved list and Home filter their posts out on the device. The
/// author is never told.
@Observable
@MainActor
public final class CommunityModeration {

    public enum ReportResult: Equatable, Sendable {
        case sent
        /// The same person reported this before: still a thank-you.
        case alreadySent
        case failed
    }

    /// Someone hidden, for Settings → Feed → Hidden authors.
    public struct HiddenAuthor: Identifiable, Equatable, Sendable {
        public let id: String
        /// `nil` once they stopped sharing.
        public let profile: CommunityProfile?
    }

    public private(set) var hiddenAuthorIDs: Set<String> = []
    public let userID: String

    private let service: any CommunityService
    private let analytics: any AnalyticsService

    public init(userID: String, service: any CommunityService, analytics: any AnalyticsService = NoopAnalyticsService()) {
        self.userID = userID
        self.service = service
        self.analytics = analytics
    }

    /// Follows the hidden list until the task is cancelled.
    public func follow() async {
        guard !userID.isEmpty else { return }
        for await ids in service.blockedUserIDsStream(for: userID) {
            hiddenAuthorIDs = ids
        }
    }

    public func canModerate(authorID: String) -> Bool {
        !userID.isEmpty && !authorID.isEmpty && authorID != userID
    }

    public func report(_ target: CommunityReportTarget, reason: CommunityReportReason) async -> ReportResult {
        guard canModerate(authorID: target.authorID) else { return .failed }
        do {
            try await service.report(target, reason: reason, by: userID)
            analytics.log(.postReported(target: target.typeName, reason: reason.rawValue))
            return .sent
        } catch CommunityError.alreadyReported {
            return .alreadySent
        } catch {
            return .failed
        }
    }

    /// Hides at once, then saves; undone if saving fails.
    @discardableResult
    public func hide(_ authorID: String) async -> Bool {
        guard canModerate(authorID: authorID) else { return false }
        let wasHidden = hiddenAuthorIDs.contains(authorID)
        hiddenAuthorIDs.insert(authorID)
        do {
            try await service.block(authorID, by: userID)
            return true
        } catch {
            if !wasHidden { hiddenAuthorIDs.remove(authorID) }
            return false
        }
    }

    @discardableResult
    public func unhide(_ authorID: String) async -> Bool {
        let wasHidden = hiddenAuthorIDs.contains(authorID)
        hiddenAuthorIDs.remove(authorID)
        do {
            try await service.unblock(authorID, by: userID)
            return true
        } catch {
            if wasHidden { hiddenAuthorIDs.insert(authorID) }
            return false
        }
    }

    /// The hidden authors with their public profiles, by name.
    public func hiddenAuthors() async -> [HiddenAuthor] {
        var result: [HiddenAuthor] = []
        for id in hiddenAuthorIDs {
            let profile = try? await service.loadProfile(for: id)
            result.append(HiddenAuthor(id: id, profile: profile ?? nil))
        }
        return result.sorted {
            ($0.profile?.displayName ?? "\u{10FFFF}", $0.id) < ($1.profile?.displayName ?? "\u{10FFFF}", $1.id)
        }
    }
}

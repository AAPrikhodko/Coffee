import Foundation

/// Whether the viewer's own new cups reach the feed, and if not, why:
/// each "off" is turned on in a different way.
enum FeedMembership: Equatable {
    case sharing
    /// Joined, then switched "Share in the feed" off in Settings.
    case paused
    /// An account that has not joined.
    case notMember
    /// A guest: publishing needs an account.
    case guest

    var isOff: Bool { self != .sharing }

    /// Until the server has answered nothing is claimed: a member would
    /// see "you are not sharing" flash by on every launch.
    static func make(
        isPersistent: Bool,
        hasLoaded: Bool,
        isMember: Bool,
        isSharing: Bool
    ) -> FeedMembership {
        guard isPersistent else { return .guest }
        guard hasLoaded else { return .sharing }
        if isSharing { return .sharing }
        return isMember ? .paused : .notMember
    }
}

extension CommunitySharingCoordinator {
    var feedMembership: FeedMembership {
        .make(
            isPersistent: isPermanentAccount,
            hasLoaded: hasLoadedMembership,
            isMember: isMember,
            isSharing: isSharing
        )
    }
}

import Foundation

/// A member's public community profile, `/publicProfiles/{uid}` (C137).
///
/// Exists only after the user agreed to share. Identity fields are
/// written by the app (kept in step with the private profile); `stats`
/// and the moderation flag come from Cloud Functions and are
/// read-only here.
public struct CommunityProfile: Equatable, Sendable, Identifiable {

    public struct Stats: Equatable, Sendable {
        public let cups: Int
        public let countries: Int
        public let cities: Int
        public let places: Int
        /// Cheers on visible posts (C142).
        public let cheers: Int
        /// C143: what the public profile says.
        public let highlights: ProfileHighlights

        public static let zero = Stats(cups: 0, countries: 0, cities: 0, places: 0)

        public init(
            cups: Int,
            countries: Int,
            cities: Int,
            places: Int,
            cheers: Int = 0,
            highlights: ProfileHighlights = .empty
        ) {
            self.cups = cups
            self.countries = countries
            self.cities = cities
            self.places = places
            self.cheers = cheers
            self.highlights = highlights
        }
    }

    public let userID: String
    /// "Andrei P." — see `CommunityDisplayName`.
    public let displayName: String
    public let avatarURL: URL?
    public let countryCode: String
    public let achievementIDs: [String]
    public let joinedAt: Date
    public let stats: Stats
    public let postingSuspended: Bool
    /// 2026-12-16: "Share in the feed" is off. The profile and posts
    /// already out stay; new records are saved as "Only me".
    public let sharingPaused: Bool

    public var id: String { userID }

    public init(
        userID: String,
        displayName: String,
        avatarURL: URL?,
        countryCode: String,
        achievementIDs: [String],
        joinedAt: Date,
        stats: Stats = .zero,
        postingSuspended: Bool = false,
        sharingPaused: Bool = false
    ) {
        self.userID = userID
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.countryCode = countryCode
        self.achievementIDs = achievementIDs
        self.joinedAt = joinedAt
        self.stats = stats
        self.postingSuspended = postingSuspended
        self.sharingPaused = sharingPaused
    }

}

/// What the app sends when a user joins the community.
public struct CommunityJoinRequest: Equatable, Sendable {
    public let userID: String
    public let displayName: String
    public let avatarURL: URL?
    public let countryCode: String
    public let achievementIDs: [String]

    public init(
        userID: String,
        displayName: String,
        avatarURL: URL?,
        countryCode: String,
        achievementIDs: [String]
    ) {
        self.userID = userID
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.countryCode = countryCode
        self.achievementIDs = achievementIDs
    }
}

extension CommunityProfile {
    /// A copy with the given client-owned fields changed.
    func replacing(
        displayName: String? = nil,
        avatarURL: URL?? = nil,
        countryCode: String? = nil,
        achievementIDs: [String]? = nil,
        sharingPaused: Bool? = nil
    ) -> CommunityProfile {
        CommunityProfile(
            userID: userID,
            displayName: displayName ?? self.displayName,
            avatarURL: avatarURL ?? self.avatarURL,
            countryCode: countryCode ?? self.countryCode,
            achievementIDs: achievementIDs ?? self.achievementIDs,
            joinedAt: joinedAt,
            stats: stats,
            postingSuspended: postingSuspended,
            sharingPaused: sharingPaused ?? self.sharingPaused
        )
    }
}

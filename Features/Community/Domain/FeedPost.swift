import Foundation

/// One post of the community feed, `/feed/{postID}` (C137).
///
/// Written only by the `syncFeedPost` Cloud Function from a shared
/// record; the post id equals the record id. Fields the author chose
/// to hide (`price`, photos) are simply absent.
public struct FeedPost: Equatable, Sendable, Identifiable {

    /// A post younger than this keeps the feed's LIVE dot on.
    public static let liveWindow: TimeInterval = 15 * 60

    public enum Status: String, Sendable {
        case pending, visible, hidden, rejected
    }

    public struct Author: Equatable, Sendable {
        public let userID: String
        public let displayName: String
        public let avatarURL: URL?
        public let countryCode: String?

        public init(userID: String, displayName: String, avatarURL: URL?, countryCode: String?) {
            self.userID = userID
            self.displayName = displayName
            self.avatarURL = avatarURL
            self.countryCode = countryCode
        }
    }

    /// The public part of the record's place: no coordinates. The
    /// address is shared since 2026-12-15 (the member accepts it when
    /// turning sharing on), so a pin without a café still opens in Maps.
    public struct Place: Equatable, Sendable {
        public let name: String?
        public let cityName: String?
        public let countryCode: String?
        public let mapItemID: String?
        public let placeTypeID: String?
        public let address: String?

        public init(
            name: String?, cityName: String?, countryCode: String?, mapItemID: String?, placeTypeID: String?,
            address: String? = nil
        ) {
            self.name = name
            self.cityName = cityName
            self.countryCode = countryCode
            self.mapItemID = mapItemID
            self.placeTypeID = placeTypeID
            self.address = address
        }
    }

    /// A user-defined drink travels with its name and emoji, because
    /// viewers do not have the author's custom catalogue.
    public struct CustomDrink: Equatable, Sendable {
        public let name: String
        public let emoji: String

        public init(name: String, emoji: String) {
            self.name = name
            self.emoji = emoji
        }
    }

    public let id: String
    public let author: Author
    public let drinkTypeID: String
    public let customDrink: CustomDrink?
    public let drinkSizeID: String?
    public let price: Money?
    public let rating: Int?
    public let review: String?
    public let place: Place
    public let photoURLs: [URL]
    public let drankAt: Date
    public let createdAt: Date
    public let cheersCount: Int
    public let status: Status

    public init(
        id: String,
        author: Author,
        drinkTypeID: String,
        customDrink: CustomDrink? = nil,
        drinkSizeID: String?,
        price: Money?,
        rating: Int?,
        review: String?,
        place: Place,
        photoURLs: [URL],
        drankAt: Date,
        createdAt: Date,
        cheersCount: Int,
        status: Status
    ) {
        self.id = id
        self.author = author
        self.drinkTypeID = drinkTypeID
        self.customDrink = customDrink
        self.drinkSizeID = drinkSizeID
        self.price = price
        self.rating = rating
        self.review = review
        self.place = place
        self.photoURLs = photoURLs
        self.drankAt = drankAt
        self.createdAt = createdAt
        self.cheersCount = cheersCount
        self.status = status
    }

    public func isLive(now: Date = .now) -> Bool {
        now.timeIntervalSince(createdAt) < Self.liveWindow
    }
}

/// Where the next feed page starts: the last post already shown.
public struct FeedCursor: Equatable, Sendable {
    public let createdAt: Date
    public let postID: String

    public init(createdAt: Date, postID: String) {
        self.createdAt = createdAt
        self.postID = postID
    }

    public init(after post: FeedPost) {
        self.init(createdAt: post.createdAt, postID: post.id)
    }
}

public struct FeedPage: Equatable, Sendable {
    public let posts: [FeedPost]
    /// `nil` when this page was the last one.
    public let nextCursor: FeedCursor?

    public init(posts: [FeedPost], nextCursor: FeedCursor?) {
        self.posts = posts
        self.nextCursor = nextCursor
    }
}

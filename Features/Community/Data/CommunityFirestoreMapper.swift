import Foundation
import FirebaseFirestore

/// Firestore ⇄ domain for the community collections (C137).
///
/// Field names are the contract with `firestore.rules`, the
/// `syncFeedPost` Cloud Function and `docs/community-data-model.md`.
public struct CommunityFirestoreMapper: Sendable {

    public init() {}

    public enum DecodingError: Error, Equatable {
        case missingOrInvalidField(String)
    }

    // MARK: - Field keys

    public enum Collection {
        public static let publicProfiles = "publicProfiles"
        public static let feed = "feed"
        public static let cheers = "cheers"
        /// 2026-12-15: `users/{uid}/wantToTry/{postID}`, the saver's own list.
        public static let wantToTry = "wantToTry"
        public static let reports = "reports"
        public static let users = "users"
        public static let blocks = "blocks"
    }

    public enum ProfileKey {
        public static let displayName = "displayName"
        public static let avatarURL = "avatarURL"
        public static let countryCode = "countryCode"
        public static let achievementIDs = "achievementIDs"
        public static let joinedAt = "joinedAt"
        public static let updatedAt = "updatedAt"
        public static let postsClearedAt = "postsClearedAt"
        public static let stats = "stats"
        public static let postingSuspended = "postingSuspended"
        /// 2026-12-16: written by the owner; `true` while sharing is off.
        public static let sharingPaused = "sharingPaused"
    }

    public enum StatsKey {
        public static let cups = "cups"
        public static let countries = "countries"
        public static let cities = "cities"
        public static let places = "places"
        public static let cheers = "cheers"
        public static let highlights = "highlights"
    }

    /// C143: `stats.highlights`, written by the server.
    public enum HighlightsKey {
        public static let topDrink = "topDrink"
        public static let topCity = "topCity"
        public static let ratingAverage = "ratingAverage"
        public static let ratedCount = "ratedCount"
        public static let timeOfDay = "timeOfDay"
        public static let bestCup = "bestCup"
        public static let countryCodes = "countryCodes"
        public static let cityKeys = "cityKeys"
        public static let placeKeys = "placeKeys"
        public static let drinkTypeIDs = "drinkTypeIDs"
    }

    public enum PostKey {
        public static let authorID = "authorID"
        public static let authorDisplayName = "authorDisplayName"
        public static let authorAvatarURL = "authorAvatarURL"
        public static let authorCountryCode = "authorCountryCode"
        public static let drinkTypeID = "drinkTypeID"
        public static let drinkName = "drinkName"
        public static let drinkEmoji = "drinkEmoji"
        public static let drinkSizeID = "drinkSizeID"
        public static let priceAmount = "priceAmount"
        public static let priceCurrency = "priceCurrency"
        public static let rating = "rating"
        public static let review = "review"
        public static let place = "place"
        public static let photoURLs = "photoURLs"
        public static let drankAt = "drankAt"
        public static let createdAt = "createdAt"
        public static let cheersCount = "cheersCount"
        public static let status = "status"
    }

    public enum PlaceKey {
        public static let name = "name"
        public static let cityName = "cityName"
        public static let countryCode = "countryCode"
        public static let mapItemID = "mapItemID"
        public static let placeTypeID = "placeTypeID"
        public static let address = "address"
    }

    public enum ReportKey {
        public static let reporterID = "reporterID"
        public static let targetType = "targetType"
        public static let targetID = "targetID"
        public static let authorID = "authorID"
        public static let reason = "reason"
        public static let createdAt = "createdAt"
    }

    // MARK: - Encoding (client-owned fields only)

    /// A new public profile. Timestamps are server timestamps: the rules
    /// require them to equal the request time.
    public func encodeJoin(_ request: CommunityJoinRequest) -> [String: Any] {
        var dict: [String: Any] = [
            ProfileKey.displayName: request.displayName,
            ProfileKey.countryCode: request.countryCode,
            ProfileKey.achievementIDs: request.achievementIDs,
            ProfileKey.joinedAt: FieldValue.serverTimestamp(),
            ProfileKey.updatedAt: FieldValue.serverTimestamp(),
        ]
        if let avatarURL = request.avatarURL {
            dict[ProfileKey.avatarURL] = avatarURL.absoluteString
        }
        return dict
    }

    public func encodeReport(
        _ target: CommunityReportTarget,
        reason: CommunityReportReason,
        reporterID: String
    ) -> [String: Any] {
        [
            ReportKey.reporterID: reporterID,
            ReportKey.targetType: target.typeName,
            ReportKey.targetID: target.targetID,
            ReportKey.authorID: target.authorID,
            ReportKey.reason: reason.rawValue,
            ReportKey.createdAt: FieldValue.serverTimestamp(),
        ]
    }

    // MARK: - Decoding

    public func decodeProfile(_ data: [String: Any], documentID: String) throws -> CommunityProfile {
        let stats = data[ProfileKey.stats] as? [String: Any] ?? [:]
        return CommunityProfile(
            userID: documentID,
            displayName: try Self.requireString(data, ProfileKey.displayName),
            avatarURL: Self.url(data[ProfileKey.avatarURL]),
            countryCode: data[ProfileKey.countryCode] as? String ?? "",
            achievementIDs: data[ProfileKey.achievementIDs] as? [String] ?? [],
            joinedAt: try Self.requireDate(data, ProfileKey.joinedAt),
            stats: CommunityProfile.Stats(
                cups: Self.int(stats[StatsKey.cups]),
                countries: Self.int(stats[StatsKey.countries]),
                cities: Self.int(stats[StatsKey.cities]),
                places: Self.int(stats[StatsKey.places]),
                cheers: Self.int(stats[StatsKey.cheers]),
                highlights: Self.decodeHighlights(stats[StatsKey.highlights])
            ),
            postingSuspended: data[ProfileKey.postingSuspended] as? Bool ?? false,
            sharingPaused: data[ProfileKey.sharingPaused] as? Bool ?? false
        )
    }

    public func decodePost(_ data: [String: Any], documentID: String) throws -> FeedPost {
        let placeData = data[PostKey.place] as? [String: Any] ?? [:]
        let price: Money? = {
            guard let amount = data[PostKey.priceAmount] as? String,
                  let decimal = Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX")),
                  let currency = data[PostKey.priceCurrency] as? String,
                  !currency.isEmpty
            else { return nil }
            return Money(amount: decimal, currencyCode: currency)
        }()
        let customDrink: FeedPost.CustomDrink? = {
            guard let name = data[PostKey.drinkName] as? String, !name.isEmpty else { return nil }
            return FeedPost.CustomDrink(name: name, emoji: data[PostKey.drinkEmoji] as? String ?? "")
        }()
        let statusRaw = try Self.requireString(data, PostKey.status)
        guard let status = FeedPost.Status(rawValue: statusRaw) else {
            throw DecodingError.missingOrInvalidField(PostKey.status)
        }
        let createdAt = try Self.requireDate(data, PostKey.createdAt)

        return FeedPost(
            id: documentID,
            author: FeedPost.Author(
                userID: try Self.requireString(data, PostKey.authorID),
                displayName: try Self.requireString(data, PostKey.authorDisplayName),
                avatarURL: Self.url(data[PostKey.authorAvatarURL]),
                countryCode: Self.nonEmpty(data[PostKey.authorCountryCode])
            ),
            drinkTypeID: try Self.requireString(data, PostKey.drinkTypeID),
            customDrink: customDrink,
            drinkSizeID: Self.nonEmpty(data[PostKey.drinkSizeID]),
            price: price,
            rating: data[PostKey.rating] as? Int,
            review: Self.nonEmpty(data[PostKey.review]),
            place: FeedPost.Place(
                name: Self.nonEmpty(placeData[PlaceKey.name]),
                cityName: Self.nonEmpty(placeData[PlaceKey.cityName]),
                countryCode: Self.nonEmpty(placeData[PlaceKey.countryCode]),
                mapItemID: Self.nonEmpty(placeData[PlaceKey.mapItemID]),
                placeTypeID: Self.nonEmpty(placeData[PlaceKey.placeTypeID]),
                address: Self.nonEmpty(placeData[PlaceKey.address])
            ),
            photoURLs: (data[PostKey.photoURLs] as? [String] ?? []).compactMap { Self.url($0) },
            drankAt: (data[PostKey.drankAt] as? Timestamp)?.dateValue() ?? createdAt,
            createdAt: createdAt,
            cheersCount: max(0, Self.int(data[PostKey.cheersCount])),
            status: status
        )
    }

    // MARK: - Helpers

    private static func requireString(_ data: [String: Any], _ key: String) throws -> String {
        guard let value = data[key] as? String, !value.isEmpty else {
            throw DecodingError.missingOrInvalidField(key)
        }
        return value
    }

    /// A pending server timestamp reads as `nil` in a local snapshot;
    /// callers decode with `serverTimestampBehavior: .estimate`.
    private static func requireDate(_ data: [String: Any], _ key: String) throws -> Date {
        if let timestamp = data[key] as? Timestamp { return timestamp.dateValue() }
        if let date = data[key] as? Date { return date }
        throw DecodingError.missingOrInvalidField(key)
    }

    private static func url(_ value: Any?) -> URL? {
        guard let string = value as? String, !string.isEmpty else { return nil }
        return URL(string: string)
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else { return nil }
        return string
    }

    static func decodeHighlights(_ value: Any?) -> ProfileHighlights {
        guard let data = value as? [String: Any] else { return .empty }
        typealias K = HighlightsKey
        func text(_ value: Any?) -> String? {
            guard let text = value as? String, !text.isEmpty else { return nil }
            return text
        }
        func drink(_ value: Any?) -> ProfileHighlights.Drink? {
            guard let map = value as? [String: Any], let id = text(map["drinkTypeID"]) else { return nil }
            return .init(drinkTypeID: id, name: text(map["name"]), emoji: text(map["emoji"]))
        }
        func strings(_ value: Any?) -> [String] {
            (value as? [Any] ?? []).compactMap { $0 as? String }
        }
        let city = (data[K.topCity] as? [String: Any]).flatMap { map in
            text(map["cityName"]).map { ProfileHighlights.City(cityName: $0, countryCode: text(map["countryCode"])) }
        }
        let best = (data[K.bestCup] as? [String: Any]).flatMap { map -> ProfileHighlights.BestCup? in
            guard let postID = text(map["postID"]), let cup = drink(map["drink"]) else { return nil }
            let rating = int(map["rating"])
            guard (1...5).contains(rating) else { return nil }
            return .init(
                postID: postID,
                drink: cup,
                rating: rating,
                placeName: text(map["placeName"]),
                cityName: text(map["cityName"]),
                countryCode: text(map["countryCode"])
            )
        }
        return ProfileHighlights(
            topDrink: drink(data[K.topDrink]),
            topCity: city,
            ratingAverage: (data[K.ratingAverage] as? NSNumber)?.doubleValue,
            ratedCount: int(data[K.ratedCount]),
            timeOfDay: text(data[K.timeOfDay]).flatMap(TimeOfDayBucket.init(rawValue:)),
            bestCup: best,
            countryCodes: strings(data[K.countryCodes]),
            cityKeys: strings(data[K.cityKeys]),
            placeKeys: strings(data[K.placeKeys]),
            drinkTypeIDs: strings(data[K.drinkTypeIDs])
        )
    }

    private static func int(_ value: Any?) -> Int {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        return 0
    }
}

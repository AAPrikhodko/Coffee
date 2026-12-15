import Foundation

/// What a public profile says about a member (C143), computed by the
/// server from their visible posts into `publicProfiles/{uid}.stats.highlights`.
public struct ProfileHighlights: Equatable, Sendable {

    public struct Drink: Equatable, Sendable {
        public let drinkTypeID: String
        /// Set for the member's own drink; `nil` for a catalog drink.
        public let name: String?
        public let emoji: String?

        public init(drinkTypeID: String, name: String? = nil, emoji: String? = nil) {
            self.drinkTypeID = drinkTypeID
            self.name = name
            self.emoji = emoji
        }
    }

    public struct City: Equatable, Sendable {
        public let cityName: String
        public let countryCode: String?

        public init(cityName: String, countryCode: String?) {
            self.cityName = cityName
            self.countryCode = countryCode
        }
    }

    public struct BestCup: Equatable, Sendable {
        public let postID: String
        public let drink: Drink
        public let rating: Int
        public let placeName: String?
        public let cityName: String?
        public let countryCode: String?

        public init(postID: String, drink: Drink, rating: Int, placeName: String?, cityName: String?, countryCode: String?) {
            self.postID = postID
            self.drink = drink
            self.rating = rating
            self.placeName = placeName
            self.cityName = cityName
            self.countryCode = countryCode
        }
    }

    public var topDrink: Drink?
    public var topCity: City?
    public var ratingAverage: Double?
    public var ratedCount: Int
    public var timeOfDay: TimeOfDayBucket?
    public var bestCup: BestCup?
    public var countryCodes: [String]
    public var cityKeys: [String]
    public var placeKeys: [String]
    /// Catalog drinks only.
    public var drinkTypeIDs: [String]

    public static let empty = ProfileHighlights()

    public init(
        topDrink: Drink? = nil,
        topCity: City? = nil,
        ratingAverage: Double? = nil,
        ratedCount: Int = 0,
        timeOfDay: TimeOfDayBucket? = nil,
        bestCup: BestCup? = nil,
        countryCodes: [String] = [],
        cityKeys: [String] = [],
        placeKeys: [String] = [],
        drinkTypeIDs: [String] = []
    ) {
        self.topDrink = topDrink
        self.topCity = topCity
        self.ratingAverage = ratingAverage
        self.ratedCount = ratedCount
        self.timeOfDay = timeOfDay
        self.bestCup = bestCup
        self.countryCodes = countryCodes
        self.cityKeys = cityKeys
        self.placeKeys = placeKeys
        self.drinkTypeIDs = drinkTypeIDs
    }

    // MARK: - Keys (same as functions/src/community/profileHighlights.ts)

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func cityKey(cityName: String, countryCode: String?) -> String {
        "\(countryCode ?? "")|\(normalized(cityName))"
    }

    public static func placeKey(name: String?, cityName: String?, mapItemID: String?) -> String? {
        if let mapItemID, !mapItemID.isEmpty { return mapItemID }
        guard let name, !name.isEmpty else { return nil }
        return "\(normalized(name))|\(normalized(cityName ?? ""))"
    }
}

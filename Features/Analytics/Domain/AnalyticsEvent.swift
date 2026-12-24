import Foundation

/// A parameter value GA4 accepts: strings (≤ 100 chars) and numbers.
public enum AnalyticsValue: Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)

    public var rawValue: Any {
        switch self {
        case .string(let value): return String(value.prefix(100))
        case .int(let value): return value
        case .double(let value): return value
        }
    }
}

/// Where the add-record wizard was opened from (C103c).
public enum AnalyticsRecordSource: String, Equatable, Sendable {
    case home
    case calendar
    case map
}

/// How the user authenticated, in GA4's `method` vocabulary.
public enum AnalyticsAuthMethod: String, Equatable, Sendable {
    case email
    case apple
    case google
    case guest

    init(_ provider: AuthProvider) {
        switch provider {
        case .email: self = .email
        case .apple: self = .apple
        case .google: self = .google
        case .anonymous: self = .guest
        }
    }
}

/// Every custom event the app logs (C103c). Names follow GA4's
/// snake_case convention; `sign_up` and `login` reuse GA4's
/// recommended names so the built-in reports pick them up.
///
/// Parameters are deliberately coarse: catalogue ids (custom items
/// collapse to `"custom"`), ISO codes and flags. No free text, no
/// place names, no coordinates.
public enum AnalyticsEvent: Equatable, Sendable {

    public struct RecordInfo: Equatable, Sendable {
        public let drinkTypeID: String
        public let drinkSizeID: String
        public let placeTypeID: String
        public let currencyCode: String
        public let countryCode: String?
        public let isFree: Bool
        public let photoCount: Int
        public let rating: Int?

        public init(
            drinkTypeID: String,
            drinkSizeID: String,
            placeTypeID: String,
            currencyCode: String,
            countryCode: String?,
            isFree: Bool,
            photoCount: Int,
            rating: Int?
        ) {
            self.drinkTypeID = drinkTypeID
            self.drinkSizeID = drinkSizeID
            self.placeTypeID = placeTypeID
            self.currencyCode = currencyCode
            self.countryCode = countryCode
            self.isFree = isFree
            self.photoCount = photoCount
            self.rating = rating
        }
    }

    case recordAdded(RecordInfo, source: AnalyticsRecordSource, totalRecords: Int?)
    case recordEdited
    case recordDeleted
    case achievementUnlocked(id: String)
    case exportCSV(recordCount: Int)
    case signUp(method: AnalyticsAuthMethod)
    case login(method: AnalyticsAuthMethod)
    case guestUpgraded(method: AnalyticsAuthMethod)
    case accountDeleted
    /// C146: the community. Never the content: no names, places,
    /// photos or report text.
    case communityJoined
    case postShared(photoCount: Int, countryCode: String?)
    case cheersGiven
    case postReported(target: String, reason: String)
    /// A share card was sent or saved, not merely opened.
    case cardShared(AnalyticsShareCardKind)

    public var name: String {
        switch self {
        case .recordAdded: return "record_added"
        case .recordEdited: return "record_edited"
        case .recordDeleted: return "record_deleted"
        case .achievementUnlocked: return "achievement_unlocked"
        case .exportCSV: return "export_csv"
        case .signUp: return "sign_up"
        case .login: return "login"
        case .guestUpgraded: return "guest_upgraded"
        case .accountDeleted: return "account_deleted"
        case .communityJoined: return "community_joined"
        case .postShared: return "post_shared"
        case .cheersGiven: return "cheers_given"
        case .postReported: return "post_reported"
        case .cardShared: return "card_shared"
        }
    }

    public var parameters: [String: AnalyticsValue] {
        switch self {
        case let .recordAdded(info, source, totalRecords):
            var params: [String: AnalyticsValue] = [
                "drink": .string(info.drinkTypeID),
                "size": .string(info.drinkSizeID),
                "place_type": .string(info.placeTypeID),
                "currency": .string(info.currencyCode),
                "is_free": .int(info.isFree ? 1 : 0),
                "photo_count": .int(info.photoCount),
                "source": .string(source.rawValue),
            ]
            if let country = info.countryCode { params["country"] = .string(country) }
            if let rating = info.rating { params["rating"] = .int(rating) }
            if let totalRecords { params["total_records"] = .int(totalRecords) }
            return params
        case .achievementUnlocked(let id):
            return ["achievement_id": .string(id)]
        case .exportCSV(let count):
            return ["record_count": .int(count)]
        case .signUp(let method), .login(let method), .guestUpgraded(let method):
            return ["method": .string(method.rawValue)]
        case let .postShared(photoCount, countryCode):
            var params: [String: AnalyticsValue] = ["photo_count": .int(photoCount)]
            if let countryCode { params["country"] = .string(countryCode) }
            return params
        case let .postReported(target, reason):
            return ["target": .string(target), "reason": .string(reason)]
        case .cardShared(let kind):
            return ["card": .string(kind.rawValue)]
        case .recordEdited, .recordDeleted, .accountDeleted, .communityJoined, .cheersGiven:
            return [:]
        }
    }
}

public enum AnalyticsShareCardKind: String, Equatable, Sendable {
    case cup, map, portrait, profile
}

/// Screens reported as GA4 `screen_view` (C103c). SwiftUI has no
/// view controllers worth auto-tracking, so automatic screen
/// reporting is off (`FirebaseAutomaticScreenReportingEnabled`) and
/// each screen reports itself via `.analyticsScreen(_:)`.
public enum AnalyticsScreen: String, Equatable, Sendable, CaseIterable {
    case welcome
    case auth
    case permissions
    case home
    case charts
    case calendar
    case map
    case settings
    case addRecord = "add_record"
    case editRecord = "edit_record"
    case recordDetail = "record_detail"
    case records
    case achievements
    case achievementDetail = "achievement_detail"
    case account
    case myCatalogs = "my_catalogs"
    case linkAccount = "link_account"
    case communitySharing = "community_sharing"  // C138
    case communityFeed = "community_feed"  // C141
    case feedPost = "feed_post"  // C141
    case myCheers = "my_cheers"  // 2026-12-15
    case publicProfile = "public_profile"  // C143
    case shareCup = "share_cup"
    case shareMap = "share_map"
    case sharePortrait = "share_portrait"
    case shareProfile = "share_profile"
    case appUpdate = "app_update"
}

/// GA4 user properties (C103c). Values are coarse by design.
public enum AnalyticsUserProperty: String, Equatable, Sendable, CaseIterable {
    case loginMethod = "login_method"
    case isGuest = "is_guest"
    case recordsBucket = "records_bucket"
    case baseCurrency = "base_currency"
    case homeCountry = "home_country"

    /// Record count → range label, so the property doesn't churn on
    /// every save and reports group users meaningfully.
    public static func recordsBucket(for count: Int) -> String {
        switch count {
        case ..<1: return "0"
        case 1..<10: return "1-9"
        case 10..<50: return "10-49"
        case 50..<200: return "50-199"
        default: return "200+"
        }
    }
}

extension AnalyticsEvent.RecordInfo {
    /// Builds the coarse event payload from a saved record. Custom
    /// drinks, sizes and place types are user-named: their ids are
    /// opaque UUIDs that would only fragment reports, so they collapse
    /// to `"custom"`.
    public init(record: Record, catalogs: AppCatalogs) {
        self.init(
            drinkTypeID: catalogs.drinkType(id: record.drinkTypeID) != nil ? record.drinkTypeID : "custom",
            drinkSizeID: catalogs.drinkSize(id: record.drinkSizeID) != nil ? record.drinkSizeID : "custom",
            placeTypeID: catalogs.placeType(id: record.place.placeTypeID) != nil ? record.place.placeTypeID : "custom",
            currencyCode: record.price.currencyCode,
            countryCode: record.place.countryCode,
            isFree: record.price.amount == 0,
            photoCount: record.photoURLs.count,
            rating: record.rating
        )
    }
}

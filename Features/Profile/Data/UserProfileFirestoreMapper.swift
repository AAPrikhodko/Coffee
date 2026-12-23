import Foundation
import FirebaseFirestore

/// Pure encoder/decoder between `UserProfile` and the Firestore
/// document at `/users/{uid}`.
///
/// Storage shape
/// -------------
///
/// ```text
/// /users/{uid}: {
///   userID:            "<uid>"
///   firstName:         "Andrei"
///   lastName:          "Volkov"            (optional)
///   countryCode:       "RU"                (ISO 3166-1 alpha-2)
///   baseCurrencyCode:  "RUB"               (ISO 4217)
///   avatarURL:         "https://..."       (optional)
///   privacyAcceptedAt: Timestamp
///   createdAt:         Timestamp
///   updatedAt:         Timestamp
///   appVersion:        "1.0 (3)"           (optional, build 3 and later)
/// }
/// ```
///
/// Why pull mapping out of the service
/// -----------------------------------
///
/// Mirroring `RecordFirestoreMapper`: `FirestoreUserProfileService`
/// owns SDK glue (snapshot listeners, error mapping); the mapper is
/// pure data manipulation that round-trips dictionaries against
/// fixtures with no emulator required. Keeps the wire format an
/// explicit, reviewable artefact.
///
/// Notes on representation
/// -----------------------
///
/// - **`userID` is duplicated** in the document body even though it's
///   already the document id. It mirrors `Record`'s shape, simplifies
///   admin queries that copy data out of Firestore, and gives security
///   rules a uniform contract ("ownership claim lives in `userID`")
///   if we ever extend them to validate profile writes the way they
///   already validate record writes.
///
/// - **`avatarURL` is stored as a raw string**, not a Firestore
///   reference. The actual binary lives in Firebase Storage; the URL
///   is just the rendered download URL. Storing as string keeps the
///   doc decodable on clients that don't have Storage SDK linked.
///
/// - **`createdAt` and `updatedAt` are client clocks**, consistent
///   with `RecordFirestoreMapper`. We accept the (small) clock-skew
///   risk in exchange for being able to return the just-saved profile
///   to the caller without a roundtrip.
///
/// - **`appVersion` is not part of `UserProfile`**: the app only writes
///   it, for the owner's statistics (who has not updated yet). Saving a
///   profile replaces the whole document, so every save carries it too.
///   With two devices it is the version of the one opened last.
public struct UserProfileFirestoreMapper: Sendable {

    private let appVersion: String?

    /// - Parameter appVersion: Written to the document; `nil` writes nothing.
    public init(appVersion: String? = AppVersion.current) {
        self.appVersion = appVersion
    }

    // MARK: - Field keys

    public enum FieldKey {
        public static let userID            = "userID"
        public static let firstName         = "firstName"
        public static let lastName          = "lastName"
        public static let countryCode       = "countryCode"
        public static let baseCurrencyCode  = "baseCurrencyCode"
        public static let avatarURL         = "avatarURL"
        public static let privacyAcceptedAt = "privacyAcceptedAt"
        public static let createdAt         = "createdAt"
        public static let updatedAt         = "updatedAt"
        public static let appVersion        = "appVersion"
    }

    // MARK: - Encoding

    /// Builds the dictionary form, ready to hand to
    /// `DocumentReference.setData(_:)`. The document id is *not*
    /// included — the service sets it via `users.document(uid)`.
    public func encode(_ profile: UserProfile) -> [String: Any] {
        var dict: [String: Any] = [
            FieldKey.userID: profile.userID,
            FieldKey.firstName: profile.firstName,
            FieldKey.countryCode: profile.countryCode,
            FieldKey.baseCurrencyCode: profile.baseCurrencyCode,
            FieldKey.privacyAcceptedAt: Timestamp(date: profile.privacyAcceptedAt),
            FieldKey.createdAt: Timestamp(date: profile.createdAt),
            FieldKey.updatedAt: Timestamp(date: profile.updatedAt),
        ]
        if let lastName = profile.lastName, !lastName.isEmpty {
            dict[FieldKey.lastName] = lastName
        }
        if let avatarURL = profile.avatarURL {
            dict[FieldKey.avatarURL] = avatarURL.absoluteString
        }
        if let appVersion {
            dict[FieldKey.appVersion] = appVersion
        }
        return dict
    }

    /// The change that brings a stored document to the installed version,
    /// or `nil` when it already says so.
    public func versionUpdate(for data: [String: Any]) -> [String: Any]? {
        guard let appVersion, data[FieldKey.appVersion] as? String != appVersion else { return nil }
        return [FieldKey.appVersion: appVersion]
    }

    // MARK: - Decoding

    /// Decoding failure modes. The service wraps these into
    /// `UserProfileError.unknown(_)` before surfacing to the UI —
    /// the field path lands in logs, the user sees a generic copy.
    public enum DecodingError: Error, Equatable {
        /// Required field missing or wrong type. Associated value is
        /// the field path.
        case missingOrInvalidField(String)
        /// Document id doesn't match the embedded `userID` field, or
        /// the embedded `userID` is empty/missing. Either is a sign
        /// of corrupted data we'd rather fail loudly on than silently
        /// produce a profile bound to the wrong user.
        case userIDMismatch(documentID: String, embeddedUserID: String?)
        /// The `avatarURL` field is present but doesn't parse as a URL.
        case invalidAvatarURL(String)
    }

    /// Reads a Firestore document body into a `UserProfile`.
    ///
    /// - Parameter data: Result of `documentSnapshot.data()`.
    /// - Parameter documentID: The document id (the user's uid).
    public func decode(_ data: [String: Any], documentID: String) throws -> UserProfile {
        let embeddedUserID = data[FieldKey.userID] as? String
        guard let embeddedUserID, embeddedUserID == documentID else {
            throw DecodingError.userIDMismatch(
                documentID: documentID,
                embeddedUserID: embeddedUserID
            )
        }

        let firstName       = try Self.requireString(data, key: FieldKey.firstName)
        let countryCode     = try Self.requireString(data, key: FieldKey.countryCode)
        let baseCurrency    = try Self.requireString(data, key: FieldKey.baseCurrencyCode)
        let privacyAcceptedAt = try Self.requireDate(data, key: FieldKey.privacyAcceptedAt)
        let createdAt       = try Self.requireDate(data, key: FieldKey.createdAt)
        let updatedAt       = try Self.requireDate(data, key: FieldKey.updatedAt)

        // Optionals: present-but-wrong-type is rejected, missing is
        // accepted as nil. Empty string in `lastName` is normalised
        // to nil to mirror `UserProfileDraft.build`.
        let lastName: String?
        if let raw = data[FieldKey.lastName] {
            guard let str = raw as? String else {
                throw DecodingError.missingOrInvalidField(FieldKey.lastName)
            }
            lastName = str.isEmpty ? nil : str
        } else {
            lastName = nil
        }

        let avatarURL: URL?
        if let raw = data[FieldKey.avatarURL] {
            guard let str = raw as? String else {
                throw DecodingError.missingOrInvalidField(FieldKey.avatarURL)
            }
            if str.isEmpty {
                avatarURL = nil
            } else if let url = URL(string: str) {
                avatarURL = url
            } else {
                throw DecodingError.invalidAvatarURL(str)
            }
        } else {
            avatarURL = nil
        }

        return UserProfile(
            userID: documentID,
            firstName: firstName,
            lastName: lastName,
            countryCode: countryCode,
            baseCurrencyCode: baseCurrency,
            avatarURL: avatarURL,
            privacyAcceptedAt: privacyAcceptedAt,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    // MARK: - Field helpers

    private static func requireString(
        _ data: [String: Any],
        key: String
    ) throws -> String {
        guard let value = data[key] as? String, !value.isEmpty else {
            throw DecodingError.missingOrInvalidField(key)
        }
        return value
    }

    private static func requireDate(
        _ data: [String: Any],
        key: String
    ) throws -> Date {
        if let timestamp = data[key] as? Timestamp { return timestamp.dateValue() }
        if let date = data[key] as? Date { return date }
        throw DecodingError.missingOrInvalidField(key)
    }
}

import Foundation

/// Persisted user profile — the data we collect during extended registration
/// and later surface in Settings and use across the app (currency display,
/// regional pricing, achievements tied to the user's home country).
///
/// This is distinct from `AuthUser`: the auth user is identity (uid, email,
/// providers), the profile is preferences (name, country, currency). Keeping
/// them separated means we can re-sync auth state without invalidating the
/// profile and vice versa. The `userID` below is the same as `AuthUser.id`.
public struct UserProfile: Equatable, Sendable, Identifiable, Codable {

    public let userID: String
    public let firstName: String
    public let lastName: String?
    public let countryCode: String           // ISO 3166-1 alpha-2
    public let baseCurrencyCode: String       // ISO 4217
    public let avatarURL: URL?                // nil until upload lands (Phase 2)
    public let privacyAcceptedAt: Date
    public let createdAt: Date
    public let updatedAt: Date

    public var id: String { userID }

    public init(
        userID: String,
        firstName: String,
        lastName: String?,
        countryCode: String,
        baseCurrencyCode: String,
        avatarURL: URL?,
        privacyAcceptedAt: Date,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.userID = userID
        self.firstName = firstName
        self.lastName = lastName
        self.countryCode = countryCode
        self.baseCurrencyCode = baseCurrencyCode
        self.avatarURL = avatarURL
        self.privacyAcceptedAt = privacyAcceptedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var displayName: String {
        if let lastName, !lastName.isEmpty {
            return "\(firstName) \(lastName)"
        }
        return firstName
    }

    public var initials: String {
        let first = firstName.first.map(String.init) ?? ""
        let last = lastName?.first.map(String.init) ?? ""
        return (first + last).uppercased()
    }

    /// Stand-in first name written into an auto-seeded guest profile.
    ///
    /// Deliberately not localized: it is a sentinel as much as a label.
    /// `GuestUpgradeName` compares against it to decide whether a freshly
    /// linked account still needs a real name, and a translated value
    /// would make that check depend on the language the guest happened to
    /// run the app in.
    public static let guestPlaceholderName = "Guest"

    /// Locale-driven default profile used for anonymous (guest) sessions —
    /// they bypass the 3-step setup wizard and need a usable profile right
    /// away so Home can render with a sensible base currency, country, and
    /// display name. Privacy consent is implicitly accepted by tapping
    /// "Continue as guest" on `AuthEntryView` (the legal copy lives next to
    /// the same button), so we set `privacyAcceptedAt = now`.
    ///
    /// Falls back to `US` / `USD` when locale auto-detect returns nil so
    /// downstream stat code (FX conversion, country grouping) never sees an
    /// empty `countryCode`.  C88 polish (#10).
    public static func anonymousDefault(
        userID: String,
        now: Date = .now,
        countryCode: String? = CountryCatalog.autoDetect()?.code,
        currencyCode: String? = nil
    ) -> UserProfile {
        let resolvedCountry = (countryCode?.isEmpty == false ? countryCode! : "US")
        let resolvedCurrency: String = {
            if let explicit = currencyCode, !explicit.isEmpty { return explicit }
            if let viaCountry = CurrencyCatalog.currency(forCountry: resolvedCountry)?.code {
                return viaCountry
            }
            return "USD"
        }()
        return UserProfile(
            userID: userID,
            firstName: guestPlaceholderName,
            lastName: nil,
            countryCode: resolvedCountry,
            baseCurrencyCode: resolvedCurrency,
            avatarURL: nil,
            privacyAcceptedAt: now,
            createdAt: now,
            updatedAt: now
        )
    }
}

/// Mutable counterpart to `UserProfile`, used as the form's working copy
/// during the wizard. Holds raw picker image bytes (not yet uploaded) and
/// exposes validation so the view model never needs to re-derive rules.
///
/// Kept as a value type so the view model owns a single `@Observable`
/// source of truth, rather than one field per published property.
public struct UserProfileDraft: Equatable, Sendable {

    public var firstName: String
    public var lastName: String
    public var countryCode: String
    public var currencyCode: String
    public var avatarImageData: Data?
    /// Pre-populated avatar URL from the auth provider — typically
    /// `User.photoURL` for Google sign-ins (Google always returns a
    /// `https://lh3.googleusercontent.com/...` profile photo).
    /// Apple sign-in does NOT publish a photoURL (Apple privacy
    /// guideline). Email sign-up has no provider-side photo either.
    ///
    /// Threaded into `build()` so the persisted `UserProfile.avatarURL`
    /// inherits the provider photo on first save — closes Phase 8.5
    /// issue #4 (Google avatar passthrough). Pre-existing user-picked
    /// photo bytes (`avatarImageData`) take precedence on subsequent
    /// saves once user-initiated avatar editing unblocks (waiting on
    /// Firebase Storage Blaze unblock — see
    /// `firebase-storage-blaze-blocked` debt).
    public var avatarURL: URL?
    public var hasAcceptedPrivacy: Bool

    public init(
        firstName: String = "",
        lastName: String = "",
        countryCode: String = "",
        currencyCode: String = "",
        avatarImageData: Data? = nil,
        avatarURL: URL? = nil,
        hasAcceptedPrivacy: Bool = false
    ) {
        self.firstName = firstName
        self.lastName = lastName
        self.countryCode = countryCode
        self.currencyCode = currencyCode
        self.avatarImageData = avatarImageData
        self.avatarURL = avatarURL
        self.hasAcceptedPrivacy = hasAcceptedPrivacy
    }

    // MARK: - Validation

    public enum Field: Hashable, Sendable {
        case firstName
        case country
        case currency
        case privacy
    }

    public var invalidFields: Set<Field> {
        var fields: Set<Field> = []
        if firstName.trimmingCharacters(in: .whitespaces).isEmpty {
            fields.insert(.firstName)
        }
        if countryCode.isEmpty {
            fields.insert(.country)
        }
        if currencyCode.isEmpty {
            fields.insert(.currency)
        }
        if !hasAcceptedPrivacy {
            fields.insert(.privacy)
        }
        return fields
    }

    public var isValid: Bool { invalidFields.isEmpty }

    // MARK: - Normalisation

    /// Returns a persisted `UserProfile` assuming the draft is valid.
    /// Callers must check `isValid` first; violating that precondition
    /// returns `nil` rather than throwing to keep the hot path allocation-free.
    public func build(userID: String, now: Date = .now) -> UserProfile? {
        guard isValid else { return nil }
        let trimmedFirst = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLast = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        return UserProfile(
            userID: userID,
            firstName: trimmedFirst,
            lastName: trimmedLast.isEmpty ? nil : trimmedLast,
            countryCode: countryCode,
            baseCurrencyCode: currencyCode,
            avatarURL: avatarURL,
            privacyAcceptedAt: now,
            createdAt: now,
            updatedAt: now
        )
    }
}

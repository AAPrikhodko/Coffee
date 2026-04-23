import Foundation

/// Identity provider used to sign a user in.
///
/// Raw values match Firebase Auth provider IDs so a future `FirebaseAuthService`
/// can map `UserInfo.providerID` directly onto this enum without a translation
/// layer.
public enum AuthProvider: String, Sendable, CaseIterable, Codable {
    case email = "password"
    case apple = "apple.com"
    case google = "google.com"
    case anonymous = "anonymous"
}

/// Immutable value object describing the signed-in account as seen by the app.
///
/// Everything above the service boundary consumes `AuthUser` — the real Firebase
/// `User` never leaks into view models, views, or tests. `id` is stable for the
/// account's lifetime and is the Firestore document key under `users/{uid}`.
public struct AuthUser: Sendable, Identifiable, Equatable, Hashable {
    public let id: String
    public let email: String?
    public let displayName: String?
    public let photoURL: URL?
    public let isAnonymous: Bool
    public let isEmailVerified: Bool
    public let providers: Set<AuthProvider>
    public let createdAt: Date
    public let lastSignInAt: Date

    public init(
        id: String,
        email: String? = nil,
        displayName: String? = nil,
        photoURL: URL? = nil,
        isAnonymous: Bool = false,
        isEmailVerified: Bool = false,
        providers: Set<AuthProvider> = [],
        createdAt: Date = .now,
        lastSignInAt: Date = .now
    ) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.photoURL = photoURL
        self.isAnonymous = isAnonymous
        self.isEmailVerified = isEmailVerified
        self.providers = providers
        self.createdAt = createdAt
        self.lastSignInAt = lastSignInAt
    }

    /// `true` when the account has a real identity provider attached and can be
    /// recovered on another device — the inverse of "throwaway anonymous user".
    public var isPersistent: Bool {
        !isAnonymous && providers.contains(where: { $0 != .anonymous })
    }
}

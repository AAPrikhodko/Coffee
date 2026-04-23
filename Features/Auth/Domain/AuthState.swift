import Foundation

/// Authoritative, mutually-exclusive states of the authentication flow.
///
/// `AuthViewModel` and the top-level `AppRouter` both react to `AuthState` —
/// it is the single source of truth for "should we show Welcome / Auth /
/// Main app" decisions. Keep this enum small on purpose; per-provider and
/// per-form transient state (loading, validation errors) lives inside
/// `AuthViewModel`.
public enum AuthState: Sendable, Equatable {
    /// Initial state before the first session check completes.
    case initializing

    /// No user is signed in. The app shows Welcome / Auth.
    case signedOut

    /// A user is signed in (could be anonymous, email, Apple, Google).
    case signedIn(AuthUser)

    public var user: AuthUser? {
        if case .signedIn(let user) = self { return user }
        return nil
    }

    public var isSignedIn: Bool { user != nil }

    public var isAnonymous: Bool { user?.isAnonymous ?? false }

    /// `true` while the app is still resolving the initial session — used to
    /// gate the launch screen before the router decides the first destination.
    public var isInitializing: Bool {
        if case .initializing = self { return true }
        return false
    }
}

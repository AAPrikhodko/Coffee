import Foundation

/// Top-level screen the app router selects based on session + welcome state.
///
/// There are only four valid destinations. The router maps every combination
/// of (`AuthState`, `hasCompletedWelcome`) onto exactly one of them:
///
///     +------------------+-----------------------+-------------------+
///     | AuthState        | hasCompletedWelcome   | RootDestination   |
///     +------------------+-----------------------+-------------------+
///     | .initializing    | —                     | .launching        |
///     | .signedOut       | false                 | .welcome          |
///     | .signedOut       | true                  | .authentication   |
///     | .signedIn(user)  | —                     | .main(user)       |
///     +------------------+-----------------------+-------------------+
///
/// Once the user is signed in we consider the welcome flow completed even
/// if they never explicitly tapped through it — signing in is a stronger
/// signal of "engaged user" than the pager, and re-showing it on the next
/// sign-out would feel broken.
public enum RootDestination: Equatable, Sendable {
    /// Initial splash — awaiting the first `AuthState` event.
    case launching

    /// First-run onboarding pager.
    case welcome

    /// Provider picker / email forms.
    case authentication

    /// The authenticated main app.
    case main(AuthUser)

    // MARK: - Conveniences

    public var requiresAuthUI: Bool {
        switch self {
        case .welcome, .authentication: return true
        case .launching, .main:         return false
        }
    }

    public var authenticatedUser: AuthUser? {
        if case .main(let user) = self { return user }
        return nil
    }

    /// Pure mapping from the external inputs to a destination.
    /// Extracted so tests can cover all four quadrants without spinning up
    /// an actual `AppRouter`.
    public static func resolve(
        authState: AuthState,
        hasCompletedWelcome: Bool
    ) -> RootDestination {
        switch authState {
        case .initializing:
            return .launching
        case .signedIn(let user):
            return .main(user)
        case .signedOut:
            return hasCompletedWelcome ? .authentication : .welcome
        }
    }
}

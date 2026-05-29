import Foundation

/// Top-level screen the app router selects based on session, welcome,
/// profile, and permissions state.
///
/// Resolution table:
///
///     +------------------+-----+---------+---------+----------------------+
///     | AuthState        | WC  | Profile | PermsWC | RootDestination      |
///     +------------------+-----+---------+---------+----------------------+
///     | .initializing    | —   | —       | —       | .launching           |
///     | .signedOut       | N   | —       | —       | .welcome             |
///     | .signedOut       | Y   | —       | —       | .authentication      |
///     | .signedIn(u)     | —   | nil     | —       | .profileSetup(u)     |
///     | .signedIn(u)     | —   | p       | N       | .permissionsFlow(u,p)|
///     | .signedIn(u)     | —   | p       | Y       | .main(u, p)          |
///     +------------------+-----+---------+---------+----------------------+
///
/// `WC` = hasCompletedWelcome, `PermsWC` = hasCompletedPermissionsFlow.
///
/// Once the user is signed in we consider the welcome pager completed
/// even if they never tapped through it (see `AppRouter.refreshDestination`).
public enum RootDestination: Equatable, Sendable {
    /// Initial splash — awaiting the first `AuthState` event.
    case launching

    /// First-run onboarding pager.
    case welcome

    /// Provider picker / email forms.
    case authentication

    /// Signed-in user who has not finished the extended-registration wizard.
    case profileSetup(AuthUser)

    /// Signed-in user with a profile who has not finished the permissions
    /// wizard yet. Carries the profile so the main tabs can be pre-rendered
    /// during the transition animation.
    case permissionsFlow(AuthUser, UserProfile)

    /// Fully onboarded authenticated main app.
    case main(AuthUser, UserProfile)

    // MARK: - Conveniences

    public var requiresAuthUI: Bool {
        switch self {
        case .welcome, .authentication:                return true
        case .launching, .profileSetup,
             .permissionsFlow, .main:                  return false
        }
    }

    public var authenticatedUser: AuthUser? {
        switch self {
        case .launching, .welcome, .authentication:    return nil
        case .profileSetup(let user):                  return user
        case .permissionsFlow(let user, _):            return user
        case .main(let user, _):                       return user
        }
    }

    public var currentProfile: UserProfile? {
        switch self {
        case .launching, .welcome, .authentication, .profileSetup: return nil
        case .permissionsFlow(_, let profile):                    return profile
        case .main(_, let profile):                               return profile
        }
    }

    /// Pure mapping from external inputs to a destination. Extracted so
    /// tests can cover every quadrant without spinning up an `AppRouter`.
    ///
    /// **Anonymous (guest) special case (C87.3 polish):** when the signed-in
    /// user is anonymous and no profile has loaded yet we keep showing the
    /// launching splash instead of routing through `.profileSetup(user)`.
    /// `AppRouter` kicks an auto-seed task on the first nil-profile emission
    /// for anonymous accounts (see `autoSeedAnonymousProfileIfNeeded`); that
    /// save typically lands within ~300-500ms, after which the next
    /// `handleProfileUpdate(saved)` call drives the destination straight to
    /// `.main`. Staying on `.launching` during that window prevents the
    /// "Давай знакомиться" wizard from briefly flashing on screen — a smoke
    /// complaint surfaced after C88.
    public static func resolve(
        authState: AuthState,
        hasCompletedWelcome: Bool,
        profile: UserProfile?,
        hasCompletedPermissions: Bool
    ) -> RootDestination {
        switch authState {
        case .initializing:
            return .launching
        case .signedOut:
            return hasCompletedWelcome ? .authentication : .welcome
        case .signedIn(let user):
            guard let profile else {
                if user.isAnonymous { return .launching }
                return .profileSetup(user)
            }
            guard hasCompletedPermissions else { return .permissionsFlow(user, profile) }
            return .main(user, profile)
        }
    }
}

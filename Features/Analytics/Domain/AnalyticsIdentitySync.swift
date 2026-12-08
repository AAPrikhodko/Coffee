import Foundation

/// Keeps the analytics identity in step with auth (C103c): the
/// Firebase UID as GA4 user id (pseudonymous, never name or email),
/// plus `is_guest` and `login_method` user properties. Sign-out
/// clears all three so the next account starts clean.
public enum AnalyticsIdentitySync {

    /// Runs until the stream ends or the task is cancelled. Started
    /// once from `RootView.task`.
    public static func run(authService: AuthService, analytics: AnalyticsService) async {
        for await state in authService.stateStream {
            apply(state, to: analytics)
        }
    }

    static func apply(_ state: AuthState, to analytics: AnalyticsService) {
        switch state {
        case .initializing:
            return
        case .signedOut:
            analytics.setUserID(nil)
            analytics.setUserProperty(nil, for: .isGuest)
            analytics.setUserProperty(nil, for: .loginMethod)
        case .signedIn(let user):
            analytics.setUserID(user.id)
            analytics.setUserProperty(user.isAnonymous ? "true" : "false", for: .isGuest)
            analytics.setUserProperty(loginMethod(for: user).rawValue, for: .loginMethod)
        }
    }

    /// The real provider wins over `anonymous` (a linked guest still
    /// lists it); Apple before Google before email when several are
    /// linked, so the value is stable.
    static func loginMethod(for user: AuthUser) -> AnalyticsAuthMethod {
        for provider in [AuthProvider.apple, .google, .email] where user.providers.contains(provider) {
            return AnalyticsAuthMethod(provider)
        }
        return .guest
    }
}

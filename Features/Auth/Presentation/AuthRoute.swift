import Foundation

/// Navigation destinations inside the auth flow.
///
/// Kept deliberately small — extended registration (name, country, base
/// currency, avatar) lives on its own stack in C13, so the auth flow only
/// needs to distinguish "sign in" from "sign up" once the user has chosen
/// the email path.
///
/// **History note (C87.5):** an earlier `.emailLookup` route probed
/// Firebase with `fetchSignInMethods(forEmail:)` to auto-route the user
/// into either `.signIn` or `.signUp` after a single email entry. Firebase
/// **Email Enumeration Protection** (default-on for new projects) makes
/// that probe always return empty, which silently broke the routing —
/// returning users got pushed into sign-up and then blocked with
/// `emailAlreadyInUse` server-side. We replaced the lookup with two
/// explicit entry points on `AuthEntryView` (Sign in with Email / Sign up)
/// that skip the probe entirely. EEP-immune and honest about intent.
public enum AuthRoute: Hashable, Sendable {
    case signIn
    case signUp
}

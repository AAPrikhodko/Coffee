import Foundation

/// Navigation destinations inside the auth flow.
///
/// Kept deliberately small — extended registration (name, country, base
/// currency, avatar) lives on its own stack in C13, so the auth flow only
/// needs to distinguish "sign in" from "sign up" once the user has chosen
/// the email path.
///
/// `.emailLookup` is the Apple-style intermediate step that asks for the
/// email first, probes Firebase via `AuthService.emailExists(_:)`, and then
/// routes the user into either `.signIn` (existing account) or `.signUp`
/// (new account). C87.1 polish — replaces the old `Continue with Email →
/// always Create your account` flow that confused returning users.
public enum AuthRoute: Hashable, Sendable {
    case emailLookup
    case signIn
    case signUp
}

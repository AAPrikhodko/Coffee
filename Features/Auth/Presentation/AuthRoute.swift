import Foundation

/// Navigation destinations inside the auth flow.
///
/// Kept deliberately small — extended registration (name, country, base
/// currency, avatar) lives on its own stack in C13, so the auth flow only
/// needs to distinguish "sign in" from "sign up" once the user has chosen
/// the email path.
public enum AuthRoute: Hashable, Sendable {
    case signIn
    case signUp
}

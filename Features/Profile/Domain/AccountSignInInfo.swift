import SwiftUI

/// What the account screen says about how you sign in (2026-12-15).
enum AccountSignInInfo {

    /// Apple first, then Google, then email — the order a person
    /// would name them; `nil` for a guest.
    static func methodKey(for providers: Set<AuthProvider>) -> LocalizedStringKey? {
        if providers.contains(.apple) { return "account.signIn.provider.apple" }
        if providers.contains(.google) { return "account.signIn.provider.google" }
        if providers.contains(.email) { return "account.signIn.provider.email" }
        return nil
    }

    /// "Hide My Email" relay addresses mean nothing to the person.
    static func isHiddenAppleEmail(_ email: String) -> Bool {
        email.lowercased().hasSuffix("@privaterelay.appleid.com")
    }
}

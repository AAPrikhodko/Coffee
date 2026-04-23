import Foundation

/// Third-party provider payload returned by the platform SDK *before* it is
/// exchanged for a Firebase `AuthCredential`. Kept as a plain value type so
/// the auth service layer stays decoupled from GoogleSignIn / AuthenticationServices.
public enum ExternalCredential: Sendable, Equatable {
    /// Payload obtained from `ASAuthorizationAppleIDCredential`.
    case apple(idToken: String, rawNonce: String, fullName: PersonNameComponents?)

    /// Payload obtained from `GIDSignIn` — accessToken may be nil for ID-only flows.
    case google(idToken: String, accessToken: String?)

    public var provider: AuthProvider {
        switch self {
        case .apple:  return .apple
        case .google: return .google
        }
    }
}

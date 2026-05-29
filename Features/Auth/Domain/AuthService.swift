import Foundation

/// Abstraction over the authentication backend.
///
/// Designed so that the rest of the app has no compile-time dependency on
/// FirebaseAuth. Concrete implementations:
///
/// - `AuthServiceMock` — in-memory, scriptable; used in previews, unit tests,
///   and before the Firebase wiring lands in C11.
/// - `FirebaseAuthService` (C11) — thin wrapper around `Auth.auth()`.
///
/// All mutation methods are `async throws` and **must** throw `AuthError` —
/// implementations translate their native errors before rethrowing so callers
/// can exhaustively pattern-match.
public protocol AuthService: AnyObject, Sendable {
    /// Most recent user known to the service. `nil` means signed out or still
    /// initializing — consult `stateStream` to disambiguate.
    var currentUser: AuthUser? { get async }

    /// Continuous stream of auth state changes.
    ///
    /// Emits `.initializing` once, then the resolved state, then every
    /// subsequent change until the iterator is cancelled. The stream is
    /// designed to be consumed exactly once by the top-level router; pass
    /// values down to children via `@Observable`.
    var stateStream: AsyncStream<AuthState> { get }

    // MARK: - Email / password

    func signInWithEmail(_ email: String, password: String) async throws -> AuthUser
    func signUpWithEmail(_ email: String, password: String) async throws -> AuthUser
    func sendPasswordResetEmail(_ email: String) async throws

    /// Probes the backend for any pre-existing sign-in methods registered
    /// against `email`. Used by the auth-entry flow to route a single
    /// "Continue with email" affordance into either the sign-in or the
    /// sign-up screen (Apple-style email-aware routing).
    ///
    /// Returns `true` if Firebase has at least one provider registered for
    /// the email (password, Apple, Google, etc.), `false` if the address is
    /// unknown.
    ///
    /// **Email Enumeration Protection caveat:** Firebase projects with EEP
    /// enabled in the Console (default for projects created after Sept 2024)
    /// will report every email as `false` to prevent account-existence
    /// probing. The downstream sign-up flow handles this gracefully — if the
    /// user lands on `EmailSignUpView` and the eventual `signUpWithEmail`
    /// fails with `emailAlreadyInUse`, the form surfaces a "Sign in instead"
    /// recovery action so the user is never blocked by a false negative.
    func emailExists(_ email: String) async throws -> Bool

    // MARK: - Anonymous

    func signInAnonymously() async throws -> AuthUser

    // MARK: - Third-party providers

    func signIn(with credential: ExternalCredential) async throws -> AuthUser

    // MARK: - Account linking (upgrade anonymous -> persistent)

    func linkEmail(_ email: String, password: String) async throws -> AuthUser
    func link(with credential: ExternalCredential) async throws -> AuthUser

    // MARK: - Session management

    func signOut() async throws
    func deleteAccount() async throws
    func reloadCurrentUser() async throws -> AuthUser?
}

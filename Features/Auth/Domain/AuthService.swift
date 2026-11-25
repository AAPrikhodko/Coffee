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

    // (No `emailExists` probe — see AuthRoute history note. Firebase EEP
    // makes the probe unreliable, the API is deprecated by Firebase, and
    // we now expose two explicit entry points on AuthEntryView instead.
    // C87.5)

    // MARK: - Anonymous

    func signInAnonymously() async throws -> AuthUser

    // MARK: - Third-party providers

    func signIn(with credential: ExternalCredential) async throws -> AuthUser

    // MARK: - Account linking (upgrade anonymous -> persistent)

    func linkEmail(_ email: String, password: String) async throws -> AuthUser
    func link(with credential: ExternalCredential) async throws -> AuthUser

    // MARK: - Session management

    func signOut() async throws
    /// Pass `appleRevocation` whenever the account has the Apple provider:
    /// the implementation re-authenticates with it and revokes the Apple
    /// token before deleting.
    func deleteAccount(appleRevocation: AppleAccountRevocation?) async throws
    func reloadCurrentUser() async throws -> AuthUser?
}

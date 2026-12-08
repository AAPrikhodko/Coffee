import Foundation

/// Decorator that reports auth outcomes to analytics (C103c) without
/// touching any auth screen: every sign-in path already funnels
/// through `AuthService`.
///
/// - `sign_up` / `login` for email, Apple, Google. Apple and Google
///   share one entry point for both, so a user whose account was
///   created within `newAccountWindow` of this sign-in counts as a
///   sign-up.
/// - `sign_up(method: guest)` for "Continue as guest" — every
///   anonymous sign-in creates a fresh account.
/// - `guest_upgraded` for linking a guest to a real provider.
/// - `account_deleted` after a successful deletion.
///
/// Failures log nothing: the error surfaces in the UI as before.
public final class AnalyticsTrackingAuthService: AuthService, @unchecked Sendable {

    static let newAccountWindow: TimeInterval = 30

    private let base: AuthService
    private let analytics: AnalyticsService

    public init(base: AuthService, analytics: AnalyticsService) {
        self.base = base
        self.analytics = analytics
    }

    public var currentUser: AuthUser? {
        get async { await base.currentUser }
    }

    public var stateStream: AsyncStream<AuthState> { base.stateStream }

    public func signInWithEmail(_ email: String, password: String) async throws -> AuthUser {
        let user = try await base.signInWithEmail(email, password: password)
        analytics.log(.login(method: .email))
        return user
    }

    public func signUpWithEmail(_ email: String, password: String) async throws -> AuthUser {
        let user = try await base.signUpWithEmail(email, password: password)
        analytics.log(.signUp(method: .email))
        return user
    }

    public func sendPasswordResetEmail(_ email: String) async throws {
        try await base.sendPasswordResetEmail(email)
    }

    public func signInAnonymously() async throws -> AuthUser {
        let user = try await base.signInAnonymously()
        analytics.log(.signUp(method: .guest))
        return user
    }

    public func signIn(with credential: ExternalCredential) async throws -> AuthUser {
        let user = try await base.signIn(with: credential)
        let method = AnalyticsAuthMethod(credential.provider)
        analytics.log(Self.isNewAccount(user) ? .signUp(method: method) : .login(method: method))
        return user
    }

    public func linkEmail(_ email: String, password: String) async throws -> AuthUser {
        let user = try await base.linkEmail(email, password: password)
        analytics.log(.guestUpgraded(method: .email))
        return user
    }

    public func link(with credential: ExternalCredential) async throws -> AuthUser {
        let user = try await base.link(with: credential)
        analytics.log(.guestUpgraded(method: AnalyticsAuthMethod(credential.provider)))
        return user
    }

    public func signOut() async throws {
        try await base.signOut()
    }

    public func deleteAccount(appleRevocation: AppleAccountRevocation?) async throws {
        try await base.deleteAccount(appleRevocation: appleRevocation)
        analytics.log(.accountDeleted)
    }

    public func reloadCurrentUser() async throws -> AuthUser? {
        try await base.reloadCurrentUser()
    }

    static func isNewAccount(_ user: AuthUser) -> Bool {
        abs(user.lastSignInAt.timeIntervalSince(user.createdAt)) <= newAccountWindow
    }
}

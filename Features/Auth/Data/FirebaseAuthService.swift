import Foundation
import FirebaseAuth

/// Production `AuthService` backed by Firebase Auth.
///
/// Responsibilities:
/// - Translate Firebase's `User` into our provider-agnostic `AuthUser`.
/// - Translate `AuthErrorCode` into `AuthError` so view models never see
///   Firebase error types.
/// - Bridge Firebase's `addStateDidChangeListener` into an `AsyncStream`
///   that every consumer (currently `AuthFlowViewModel`, later `AppRouter`)
///   can iterate with structured concurrency.
///
/// Third-party providers (Apple, Google) are recognised on the linking side,
/// but the sign-in entry points throw `.providerNotConfigured` for now —
/// C11.5 wires the real `ASAuthorizationController` / `GIDSignIn` flows and
/// reuses the credential exchange helpers below.
///
/// `FirebaseApp.configure()` **must** have run before the first instance is
/// created — we rely on `Auth.auth()` being ready.
@MainActor
public final class FirebaseAuthService: AuthService {

    // MARK: - Dependencies

    private let auth: Auth

    // MARK: - State

    private var listenerHandle: AuthStateDidChangeListenerHandle?
    private var continuations: [UUID: AsyncStream<AuthState>.Continuation] = [:]

    // MARK: - Init / deinit

    /// - Parameter auth: Injection point for tests. Defaults to
    ///   `Auth.auth()`, which is the standard Firebase singleton.
    public init(auth: Auth = Auth.auth()) {
        self.auth = auth
        installStateListener()
    }

    deinit {
        if let listenerHandle {
            auth.removeStateDidChangeListener(listenerHandle)
        }
        for continuation in continuations.values {
            continuation.finish()
        }
    }

    // MARK: - AuthService

    public var currentUser: AuthUser? {
        auth.currentUser.map(AuthUser.init(firebaseUser:))
    }

    public nonisolated var stateStream: AsyncStream<AuthState> {
        AsyncStream<AuthState> { continuation in
            let id = UUID()
            Task { @MainActor in
                self.attach(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                Task { @MainActor in
                    self.detach(id: id)
                }
            }
        }
    }

    // MARK: Email / password

    public func signInWithEmail(_ email: String, password: String) async throws -> AuthUser {
        let normalized = EmailValidator.normalize(email)
        do {
            let result = try await auth.signIn(withEmail: normalized, password: password)
            return AuthUser(firebaseUser: result.user)
        } catch {
            throw Self.map(error)
        }
    }

    public func signUpWithEmail(_ email: String, password: String) async throws -> AuthUser {
        let normalized = EmailValidator.normalize(email)
        do {
            let result = try await auth.createUser(withEmail: normalized, password: password)
            return AuthUser(firebaseUser: result.user)
        } catch {
            throw Self.map(error)
        }
    }

    public func sendPasswordResetEmail(_ email: String) async throws {
        let normalized = EmailValidator.normalize(email)
        do {
            try await auth.sendPasswordReset(withEmail: normalized)
        } catch {
            throw Self.map(error)
        }
    }

    // MARK: Anonymous

    public func signInAnonymously() async throws -> AuthUser {
        do {
            let result = try await auth.signInAnonymously()
            return AuthUser(firebaseUser: result.user)
        } catch {
            throw Self.map(error)
        }
    }

    // MARK: Third-party providers

    public func signIn(with credential: ExternalCredential) async throws -> AuthUser {
        // C11.5 replaces this stub with real provider integration.
        // Left throwing instead of a silent fallback so misconfiguration
        // shows up immediately rather than during a user report.
        throw AuthError.providerNotConfigured
    }

    // MARK: Account linking

    public func linkEmail(_ email: String, password: String) async throws -> AuthUser {
        guard let current = auth.currentUser else {
            throw AuthError.missingCredential
        }
        let normalized = EmailValidator.normalize(email)
        let credential = EmailAuthProvider.credential(withEmail: normalized, password: password)
        do {
            let result = try await current.link(with: credential)
            return AuthUser(firebaseUser: result.user)
        } catch {
            throw Self.map(error)
        }
    }

    public func link(with credential: ExternalCredential) async throws -> AuthUser {
        // Same deferral as `signIn(with:)` — enabled alongside provider wiring in C11.5.
        throw AuthError.providerNotConfigured
    }

    // MARK: Session management

    public func signOut() async throws {
        do {
            try auth.signOut()
        } catch {
            throw Self.map(error)
        }
    }

    public func deleteAccount() async throws {
        guard let current = auth.currentUser else {
            throw AuthError.missingCredential
        }
        do {
            try await current.delete()
        } catch {
            throw Self.map(error)
        }
    }

    public func reloadCurrentUser() async throws -> AuthUser? {
        guard let current = auth.currentUser else { return nil }
        do {
            try await current.reload()
            return AuthUser(firebaseUser: current)
        } catch {
            throw Self.map(error)
        }
    }

    // MARK: - State stream plumbing

    private func installStateListener() {
        listenerHandle = auth.addStateDidChangeListener { [weak self] _, firebaseUser in
            // Firebase marshals this callback onto the main thread, but we hop
            // through a Task anyway so we stay in the MainActor domain of the
            // class without importing its non-Sendable NSObject API.
            Task { @MainActor [weak self] in
                self?.broadcast(firebaseUser)
            }
        }
    }

    private func broadcast(_ firebaseUser: FirebaseAuth.User?) {
        let state: AuthState = firebaseUser.map { .signedIn(AuthUser(firebaseUser: $0)) } ?? .signedOut
        for continuation in continuations.values {
            continuation.yield(state)
        }
    }

    private func attach(id: UUID, continuation: AsyncStream<AuthState>.Continuation) {
        continuations[id] = continuation
        let initial: AuthState = auth.currentUser
            .map { .signedIn(AuthUser(firebaseUser: $0)) }
            ?? .signedOut
        continuation.yield(initial)
    }

    private func detach(id: UUID) {
        continuations[id] = nil
    }

    // MARK: - Error mapping

    /// Translates any Firebase-originated error into our domain `AuthError`.
    /// Non-Firebase errors become `.unknown` so analytics keeps a trace
    /// without leaking the concrete type upstream.
    static func map(_ error: Error) -> AuthError {
        if let authError = error as? AuthError { return authError }

        let nsError = error as NSError

        if nsError.domain == NSURLErrorDomain
            || nsError.code == NSURLErrorNotConnectedToInternet
            || nsError.code == NSURLErrorTimedOut {
            return .networkUnavailable
        }

        guard nsError.domain == AuthErrors.domain,
              let code = AuthErrorCode(rawValue: nsError.code) else {
            return .unknown(nsError.localizedDescription)
        }

        switch code {
        case .invalidEmail, .invalidRecipientEmail, .missingEmail:
            return .invalidEmail
        case .weakPassword:
            return .weakPassword
        case .wrongPassword, .invalidCredential:
            return .wrongPassword
        case .userNotFound:
            return .userNotFound
        case .emailAlreadyInUse:
            return .emailAlreadyInUse
        case .userDisabled:
            return .accountDisabled
        case .tooManyRequests:
            return .tooManyRequests
        case .networkError:
            return .networkUnavailable
        case .requiresRecentLogin:
            return .requiresRecentLogin
        case .accountExistsWithDifferentCredential, .credentialAlreadyInUse, .providerAlreadyLinked:
            return .accountExistsWithDifferentCredential
        case .invalidVerificationCode, .invalidActionCode, .expiredActionCode:
            return .invalidVerificationCode
        case .operationNotAllowed, .appNotAuthorized, .invalidAPIKey:
            return .providerNotConfigured
        case .invalidUserToken, .userTokenExpired:
            return .requiresRecentLogin
        default:
            return .unknown("FIRAuthErrorCode.\(code)")
        }
    }
}

// MARK: - AuthUser conversion

extension AuthUser {
    /// Bridge from Firebase's concrete `User` to our domain type.
    ///
    /// Collects known providers (email / apple / google / anonymous) and
    /// falls back silently for any unknown provider ID so a future Firebase
    /// SDK update that adds new identity types does not crash the converter.
    init(firebaseUser user: FirebaseAuth.User) {
        var providers: Set<AuthProvider> = []
        if user.isAnonymous {
            providers.insert(.anonymous)
        }
        for info in user.providerData {
            if let mapped = AuthProvider(rawValue: info.providerID) {
                providers.insert(mapped)
            }
        }

        self.init(
            id: user.uid,
            email: user.email,
            displayName: user.displayName,
            photoURL: user.photoURL,
            isAnonymous: user.isAnonymous,
            isEmailVerified: user.isEmailVerified,
            providers: providers,
            createdAt: user.metadata.creationDate ?? .now,
            lastSignInAt: user.metadata.lastSignInDate ?? .now
        )
    }
}

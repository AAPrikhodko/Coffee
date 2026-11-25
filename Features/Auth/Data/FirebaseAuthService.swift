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
/// Third-party providers (Apple, Google) plug into `signIn(with:)` and
/// `link(with:)` via the `ExternalCredential` enum — the platform-side
/// coordinators (`SignInWithAppleCoordinator`, `SignInWithGoogleCoordinator`)
/// produce the credential, and this service translates it into a Firebase
/// `AuthCredential` to exchange for a session.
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
        let firebaseCredential = Self.firebaseCredential(from: credential)
        do {
            let result = try await auth.signIn(with: firebaseCredential)
            if case let .apple(_, _, fullName) = credential,
               let fullName,
               let composed = Self.composeDisplayName(from: fullName),
               result.user.displayName?.isEmpty ?? true {
                // Apple sends the user's name exactly once — on the very first
                // sign-in. Persist it on the Firebase profile immediately,
                // otherwise it is lost forever on subsequent sessions.
                let change = result.user.createProfileChangeRequest()
                change.displayName = composed
                try? await change.commitChanges()
                try? await result.user.reload()
            }
            return AuthUser(firebaseUser: result.user)
        } catch {
            throw Self.map(error)
        }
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
            broadcastUpgrade(result.user)
            return AuthUser(firebaseUser: result.user)
        } catch {
            throw Self.map(error)
        }
    }

    public func link(with credential: ExternalCredential) async throws -> AuthUser {
        guard let current = auth.currentUser else {
            throw AuthError.missingCredential
        }
        let firebaseCredential = Self.firebaseCredential(from: credential)
        do {
            let result = try await current.link(with: firebaseCredential)
            broadcastUpgrade(result.user)
            return AuthUser(firebaseUser: result.user)
        } catch {
            throw Self.map(error)
        }
    }

    /// Pushes a linked user onto `stateStream` by hand.
    ///
    /// `addStateDidChangeListener` fires when the *identity* changes — sign
    /// in, sign out, token refresh — and linking a credential is none of
    /// those: the uid is deliberately the same, which is the whole point of
    /// an upgrade. So Firebase stays silent, and without this call every
    /// observer keeps the stale `AuthUser` with `isAnonymous == true`.
    /// `RootView` keys its shell on `user.id`, which also does not change,
    /// so nothing would remount and the account screen would go on offering
    /// to upgrade an account that had just been upgraded — until the next
    /// cold start.
    private func broadcastUpgrade(_ user: FirebaseAuth.User) {
        broadcast(user)
    }

    // MARK: Session management

    public func signOut() async throws {
        do {
            try auth.signOut()
        } catch {
            throw Self.map(error)
        }
    }

    public func deleteAccount(appleRevocation: AppleAccountRevocation?) async throws {
        guard let current = auth.currentUser else {
            throw AuthError.missingCredential
        }
        do {
            if let appleRevocation {
                try await current.reauthenticate(
                    with: Self.firebaseCredential(from: appleRevocation.credential)
                )
                try await auth.revokeToken(withAuthorizationCode: appleRevocation.authorizationCode)
            }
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

    // MARK: - Credential bridging

    /// Translates a platform-agnostic `ExternalCredential` into a Firebase
    /// `AuthCredential` usable with `Auth.signIn(with:)` / `User.link(with:)`.
    ///
    /// Apple uses the dedicated `OAuthProvider.appleCredential(withIDToken:rawNonce:fullName:)`
    /// factory so Firebase can propagate the user's display name on the very
    /// first sign-in. Google uses `GoogleAuthProvider.credential(withIDToken:accessToken:)`.
    static func firebaseCredential(from credential: ExternalCredential) -> AuthCredential {
        switch credential {
        case let .apple(idToken, rawNonce, fullName):
            return OAuthProvider.appleCredential(
                withIDToken: idToken,
                rawNonce: rawNonce,
                fullName: fullName
            )
        case let .google(idToken, accessToken):
            return GoogleAuthProvider.credential(
                withIDToken: idToken,
                accessToken: accessToken ?? ""
            )
        }
    }

    /// Formats Apple-provided name components as a single display-name string.
    /// Returns `nil` when there is nothing usable so we do not overwrite an
    /// existing profile with an empty value.
    static func composeDisplayName(from components: PersonNameComponents) -> String? {
        let formatter = PersonNameComponentsFormatter()
        formatter.style = .default
        let formatted = formatter.string(from: components).trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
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

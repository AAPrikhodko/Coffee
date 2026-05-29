import Foundation

/// In-memory `AuthService` used by previews, unit tests, and the UI layer
/// until `FirebaseAuthService` lands in C11.
///
/// Every mutating method can be scripted via `scenario` — callers can force
/// a specific failure, a slow response, or silent success without touching
/// the transport code. Use `.register(scenario:for:)` to override per-method
/// behaviour when a test needs finer control than the default scenario.
///
/// Thread safety: all mutable state is isolated through the `actor` and the
/// exposed `stateStream` copies its continuation under the actor before
/// yielding, so concurrent consumers see a consistent sequence.
public actor AuthServiceMock: AuthService {
    // MARK: - Scenarios

    public enum Scenario: Sendable, Equatable {
        /// Immediately returns a freshly minted user (or the pre-seeded one).
        case success

        /// Returns after `delay` seconds. Useful for exercising loading UI.
        case delayedSuccess(delay: Duration)

        /// Always fails with the given error.
        case failure(AuthError)
    }

    public enum Method: Sendable, Hashable {
        case signInEmail, signUpEmail, signInAnonymously
        case signInExternal, linkEmail, linkExternal
        case signOut, deleteAccount, sendPasswordReset, reload
        case emailExists
    }

    // MARK: - State

    private var user: AuthUser?
    private var defaultScenario: Scenario
    private var overrides: [Method: Scenario]
    /// Emails the mock treats as already-registered for `emailExists(_:)`
    /// look-ups. Tests inject the seed set; previews can leave it empty so
    /// every "Continue with email" tap routes into the sign-up form.
    private var registeredEmails: Set<String>

    private var continuations: [UUID: AsyncStream<AuthState>.Continuation] = [:]

    // MARK: - Init

    public init(
        initialUser: AuthUser? = nil,
        defaultScenario: Scenario = .success,
        overrides: [Method: Scenario] = [:],
        registeredEmails: Set<String> = []
    ) {
        self.user = initialUser
        self.defaultScenario = defaultScenario
        self.overrides = overrides
        self.registeredEmails = Set(registeredEmails.map(EmailValidator.normalize))
    }

    // MARK: - Scenario control

    public func setDefaultScenario(_ scenario: Scenario) {
        defaultScenario = scenario
    }

    public func register(scenario: Scenario, for method: Method) {
        overrides[method] = scenario
    }

    public func clearScenarioOverrides() {
        overrides.removeAll()
    }

    // MARK: - AuthService

    public var currentUser: AuthUser? {
        user
    }

    public nonisolated var stateStream: AsyncStream<AuthState> {
        AsyncStream<AuthState> { continuation in
            let id = UUID()
            Task { await self.attach(id: id, continuation: continuation) }
            continuation.onTermination = { _ in
                Task { await self.detach(id: id) }
            }
        }
    }

    public func signInWithEmail(_ email: String, password: String) async throws -> AuthUser {
        try await run(.signInEmail) {
            let user = AuthUser(
                id: Self.stableId(for: email),
                email: EmailValidator.normalize(email),
                displayName: nil,
                isAnonymous: false,
                isEmailVerified: false,
                providers: [.email],
                createdAt: .now,
                lastSignInAt: .now
            )
            return user
        }
    }

    public func signUpWithEmail(_ email: String, password: String) async throws -> AuthUser {
        try await run(.signUpEmail) {
            self.registeredEmails.insert(EmailValidator.normalize(email))
            return AuthUser(
                id: Self.stableId(for: email),
                email: EmailValidator.normalize(email),
                displayName: nil,
                isAnonymous: false,
                isEmailVerified: false,
                providers: [.email],
                createdAt: .now,
                lastSignInAt: .now
            )
        }
    }

    public func sendPasswordResetEmail(_ email: String) async throws {
        _ = try await run(.sendPasswordReset) { () -> AuthUser in
            self.user ?? .previewStub
        }
    }

    public func emailExists(_ email: String) async throws -> Bool {
        let scenario = overrides[.emailExists] ?? defaultScenario
        try await apply(scenario)
        return registeredEmails.contains(EmailValidator.normalize(email))
    }

    /// Test/preview hook — seed the in-memory registry of known emails so
    /// `emailExists(_:)` can route a lookup into the sign-in branch without
    /// going through a full sign-up first.
    public func seedRegisteredEmails(_ emails: [String]) {
        for email in emails {
            registeredEmails.insert(EmailValidator.normalize(email))
        }
    }

    public func signInAnonymously() async throws -> AuthUser {
        try await run(.signInAnonymously) {
            AuthUser(
                id: "anon_\(UUID().uuidString.prefix(8))",
                isAnonymous: true,
                providers: [.anonymous]
            )
        }
    }

    public func signIn(with credential: ExternalCredential) async throws -> AuthUser {
        try await run(.signInExternal) {
            AuthUser(
                id: Self.stableId(for: credential),
                email: nil,
                displayName: Self.displayName(from: credential),
                providers: [credential.provider]
            )
        }
    }

    public func linkEmail(_ email: String, password: String) async throws -> AuthUser {
        try await run(.linkEmail) {
            let base = self.user ?? AuthUser(id: "anon_\(UUID().uuidString.prefix(8))", isAnonymous: true, providers: [.anonymous])
            return AuthUser(
                id: base.id,
                email: EmailValidator.normalize(email),
                displayName: base.displayName,
                photoURL: base.photoURL,
                isAnonymous: false,
                isEmailVerified: false,
                providers: base.providers.union([.email]).subtracting([.anonymous]),
                createdAt: base.createdAt,
                lastSignInAt: .now
            )
        }
    }

    public func link(with credential: ExternalCredential) async throws -> AuthUser {
        try await run(.linkExternal) {
            let base = self.user ?? AuthUser(id: "anon_\(UUID().uuidString.prefix(8))", isAnonymous: true, providers: [.anonymous])
            return AuthUser(
                id: base.id,
                email: base.email,
                displayName: base.displayName ?? Self.displayName(from: credential),
                photoURL: base.photoURL,
                isAnonymous: false,
                isEmailVerified: base.isEmailVerified,
                providers: base.providers.union([credential.provider]).subtracting([.anonymous]),
                createdAt: base.createdAt,
                lastSignInAt: .now
            )
        }
    }

    public func signOut() async throws {
        let scenario = overrides[.signOut] ?? defaultScenario
        try await apply(scenario)
        setUser(nil)
    }

    public func deleteAccount() async throws {
        let scenario = overrides[.deleteAccount] ?? defaultScenario
        try await apply(scenario)
        setUser(nil)
    }

    public func reloadCurrentUser() async throws -> AuthUser? {
        _ = try await run(.reload) {
            self.user ?? AuthUser(id: "reload_\(UUID().uuidString.prefix(6))")
        }
        return user
    }

    // MARK: - Private helpers

    private func run(_ method: Method, _ make: () throws -> AuthUser) async throws -> AuthUser {
        let scenario = overrides[method] ?? defaultScenario
        try await apply(scenario)
        let newUser = try make()
        setUser(newUser)
        return newUser
    }

    private func apply(_ scenario: Scenario) async throws {
        switch scenario {
        case .success:
            return
        case .delayedSuccess(let delay):
            try await Task.sleep(for: delay)
        case .failure(let error):
            throw error
        }
    }

    private func setUser(_ newUser: AuthUser?) {
        user = newUser
        let state: AuthState = newUser.map(AuthState.signedIn) ?? .signedOut
        for continuation in continuations.values {
            continuation.yield(state)
        }
    }

    private func attach(id: UUID, continuation: AsyncStream<AuthState>.Continuation) {
        continuations[id] = continuation
        continuation.yield(user.map(AuthState.signedIn) ?? .signedOut)
    }

    private func detach(id: UUID) {
        continuations[id] = nil
    }

    private static func stableId(for email: String) -> String {
        "mock_\(EmailValidator.normalize(email).hashValue.magnitude)"
    }

    private static func stableId(for credential: ExternalCredential) -> String {
        switch credential {
        case .apple(let idToken, _, _):  return "mock_apple_\(idToken.hashValue.magnitude)"
        case .google(let idToken, _):    return "mock_google_\(idToken.hashValue.magnitude)"
        }
    }

    private static func displayName(from credential: ExternalCredential) -> String? {
        switch credential {
        case .apple(_, _, let components):
            guard let components else { return nil }
            let formatter = PersonNameComponentsFormatter()
            formatter.style = .default
            let rendered = formatter.string(from: components)
            return rendered.isEmpty ? nil : rendered
        case .google:
            return nil
        }
    }
}

// MARK: - Preview / test fixtures

public extension AuthUser {
    /// Fixed user for SwiftUI previews and snapshot tests. Intentionally not
    /// marked `@MainActor` so it can be used from any context.
    static let previewStub = AuthUser(
        id: "preview_user",
        email: "preview@example.com",
        displayName: "Preview User",
        photoURL: nil,
        isAnonymous: false,
        isEmailVerified: true,
        providers: [.email],
        createdAt: .distantPast,
        lastSignInAt: .now
    )

    static let previewAnonymous = AuthUser(
        id: "preview_anon",
        isAnonymous: true,
        providers: [.anonymous]
    )
}

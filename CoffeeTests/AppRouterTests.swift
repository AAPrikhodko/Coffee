import XCTest
@testable import Coffee

@MainActor
final class AppRouterTests: XCTestCase {

    // MARK: - Helpers

    private func makeRouter(
        initialUser: AuthUser? = nil,
        seededProfiles: [UserProfile] = [],
        welcomeCompleted: Bool = false,
        permissionsCompleted: Bool = false
    ) -> (router: AppRouter, auth: AuthServiceMock, profiles: UserProfileServiceMock, welcome: InMemoryWelcomeCompletionStore, permissions: InMemoryPermissionsFlowCompletionStore) {
        let auth = AuthServiceMock(initialUser: initialUser)
        let profiles = UserProfileServiceMock(seeded: seededProfiles)
        let welcome = InMemoryWelcomeCompletionStore(hasCompletedWelcome: welcomeCompleted)
        let permissions = InMemoryPermissionsFlowCompletionStore(initialValue: permissionsCompleted)

        let router = AppRouter(
            authService: auth,
            welcomeStore: welcome,
            profileService: profiles,
            permissionsStore: permissions
        )
        return (router, auth, profiles, welcome, permissions)
    }

    /// Kicks off `router.start()` on a detached task and returns once the
    /// router has left `.launching`. Use `waitFor(router:destination:)` when
    /// an asynchronous stream (profile observation) is also expected to
    /// settle — the first resolution may land before the profile loads.
    @discardableResult
    private func startRouterAwaitingFirstResolution(_ router: AppRouter) async -> RootDestination {
        Task { await router.start() }
        return await router.awaitFirstResolution()
    }

    private func sampleProfile(for userID: String) -> UserProfile {
        UserProfile(
            userID: userID,
            firstName: "Andrei",
            lastName: nil,
            countryCode: "RU",
            baseCurrencyCode: "RUB",
            avatarURL: nil,
            privacyAcceptedAt: .now,
            createdAt: .now,
            updatedAt: .now
        )
    }

    // MARK: - First resolution (synchronous branches)

    func test_firstResolution_signedOut_noWelcome_isWelcome() async {
        let (router, _, _, _, _) = makeRouter()
        let first = await startRouterAwaitingFirstResolution(router)
        XCTAssertEqual(first, .welcome)
    }

    func test_firstResolution_signedOut_welcomeSeen_isAuthentication() async {
        let (router, _, _, _, _) = makeRouter(welcomeCompleted: true)
        let first = await startRouterAwaitingFirstResolution(router)
        XCTAssertEqual(first, .authentication)
    }

    func test_firstResolution_signedIn_noProfile_isProfileSetup() async {
        let user = AuthUser(id: "u1", providers: [.email])
        let (router, _, _, _, _) = makeRouter(initialUser: user, welcomeCompleted: true)
        _ = await startRouterAwaitingFirstResolution(router)
        try? await waitFor(router: router) {
            if case .profileSetup = $0 { return true } else { return false }
        }
        if case .profileSetup(let resolvedUser) = router.destination {
            XCTAssertEqual(resolvedUser.id, user.id)
        } else {
            XCTFail("Expected .profileSetup, got \(router.destination)")
        }
    }

    // MARK: - Async branches that depend on profile stream

    func test_signedIn_withProfile_permissionsPending_settlesOnPermissionsFlow() async {
        let user = AuthUser(id: "u1", providers: [.email])
        let profile = sampleProfile(for: "u1")
        let (router, _, _, _, _) = makeRouter(
            initialUser: user,
            seededProfiles: [profile],
            welcomeCompleted: true,
            permissionsCompleted: false
        )
        Task { await router.start() }
        try? await waitFor(router: router) {
            $0 == .permissionsFlow(user, profile)
        }
        XCTAssertEqual(router.destination, .permissionsFlow(user, profile))
        XCTAssertEqual(router.currentProfile, profile)
    }

    func test_signedIn_withProfile_permissionsDone_settlesOnMain() async {
        let user = AuthUser(id: "u1", providers: [.email])
        let profile = sampleProfile(for: "u1")
        let (router, _, _, _, _) = makeRouter(
            initialUser: user,
            seededProfiles: [profile],
            welcomeCompleted: true,
            permissionsCompleted: true
        )
        Task { await router.start() }
        try? await waitFor(router: router) {
            $0 == .main(user, profile)
        }
        XCTAssertEqual(router.destination, .main(user, profile))
    }

    /// C87.7 polish — for a returning user with a seeded profile, the
    /// **first** non-launching destination must be the final destination
    /// (.main / .permissionsFlow), never a transient `.profileSetup`. Without
    /// the `isInitialProfileLoadInFlight` gate the router would briefly
    /// flash the "Давай знакомиться" wizard during the Firestore round-trip.
    func test_firstResolution_returningUser_skipsProfileSetupFlash() async {
        let user = AuthUser(id: "u1", providers: [.email])
        let profile = sampleProfile(for: "u1")
        let (router, _, _, _, _) = makeRouter(
            initialUser: user,
            seededProfiles: [profile],
            welcomeCompleted: true,
            permissionsCompleted: true
        )
        let first = await startRouterAwaitingFirstResolution(router)
        XCTAssertEqual(first, .main(user, profile))
        XCTAssertNotEqual(first, .profileSetup(user))
    }

    /// New-account sign-up still routes to the profile-setup wizard:
    /// `loadProfile` returns nil → `handleProfileUpdate(nil)` clears
    /// the in-flight flag → router falls through to `.profileSetup`.
    func test_firstResolution_freshSignup_routesToProfileSetup() async {
        let user = AuthUser(id: "u1", providers: [.email])
        let (router, _, _, _, _) = makeRouter(
            initialUser: user,
            seededProfiles: [],
            welcomeCompleted: true
        )
        _ = await startRouterAwaitingFirstResolution(router)
        try? await waitFor(router: router) {
            if case .profileSetup = $0 { return true } else { return false }
        }
        if case .profileSetup(let resolved) = router.destination {
            XCTAssertEqual(resolved.id, user.id)
        } else {
            XCTFail("Expected .profileSetup, got \(router.destination)")
        }
    }

    // MARK: - Intents

    func test_markWelcomeCompleted_flipsToAuthentication() async {
        let (router, _, _, welcome, _) = makeRouter()
        _ = await startRouterAwaitingFirstResolution(router)
        XCTAssertEqual(router.destination, .welcome)

        router.markWelcomeCompleted()
        XCTAssertTrue(welcome.hasCompletedWelcome)
        XCTAssertEqual(router.destination, .authentication)
    }

    func test_markProfileCompleted_advancesFromProfileSetupToPermissionsFlow() async {
        let user = AuthUser(id: "u1", providers: [.email])
        let (router, _, _, _, _) = makeRouter(initialUser: user, welcomeCompleted: true)
        _ = await startRouterAwaitingFirstResolution(router)

        let profile = sampleProfile(for: user.id)
        router.markProfileCompleted(profile)
        XCTAssertEqual(router.destination, .permissionsFlow(user, profile))
        XCTAssertEqual(router.currentProfile, profile)
    }

    func test_markPermissionsCompleted_advancesToMain() async {
        let user = AuthUser(id: "u1", providers: [.email])
        let profile = sampleProfile(for: user.id)
        let (router, _, _, _, permissions) = makeRouter(
            initialUser: user,
            seededProfiles: [profile],
            welcomeCompleted: true
        )
        Task { await router.start() }
        try? await waitFor(router: router) {
            $0 == .permissionsFlow(user, profile)
        }

        router.markPermissionsCompleted()
        XCTAssertTrue(permissions.hasCompletedPermissionsFlow)
        XCTAssertEqual(router.destination, .main(user, profile))
    }

    // MARK: - Sign-out round-trip

    func test_signOut_returnsToAuthentication_andClearsProfile() async {
        let user = AuthUser(id: "u1", providers: [.email])
        let profile = sampleProfile(for: user.id)
        let (router, _, _, _, _) = makeRouter(
            initialUser: user,
            seededProfiles: [profile],
            welcomeCompleted: true,
            permissionsCompleted: true
        )
        Task { await router.start() }
        try? await waitFor(router: router) { $0 == .main(user, profile) }

        await router.signOut()

        try? await waitFor(router: router) { $0 == .authentication }
        XCTAssertEqual(router.destination, .authentication)
        XCTAssertNil(router.currentProfile)
    }

    // MARK: - Account deletion

    private let sampleRevocation = AppleAccountRevocation(
        credential: .apple(idToken: "id", rawNonce: "nonce", fullName: nil),
        authorizationCode: "code"
    )

    func test_deleteAccount_appleLinked_revokesWithFreshAppleAuthorization() async throws {
        let user = AuthUser(id: "u1", providers: [.apple])
        let (router, auth, _, _, _) = makeRouter(initialUser: user)
        var prompts = 0

        try await router.deleteAccount(obtainAppleRevocation: {
            prompts += 1
            return self.sampleRevocation
        })

        XCTAssertEqual(prompts, 1)
        let received = await auth.lastAppleRevocation
        XCTAssertEqual(received, sampleRevocation)
        let remaining = await auth.currentUser
        XCTAssertNil(remaining)
    }

    func test_deleteAccount_withoutApple_neverPromptsApple() async throws {
        let user = AuthUser(id: "u1", providers: [.email, .google])
        let (router, auth, _, _, _) = makeRouter(initialUser: user)

        try await router.deleteAccount(obtainAppleRevocation: {
            XCTFail("Apple prompt must not appear for non-Apple accounts")
            return self.sampleRevocation
        })

        let received = await auth.lastAppleRevocation
        XCTAssertNil(received)
        let remaining = await auth.currentUser
        XCTAssertNil(remaining)
    }

    func test_deleteAccount_applePromptCancelled_keepsAccount() async {
        let user = AuthUser(id: "u1", providers: [.apple])
        let (router, auth, _, _, _) = makeRouter(initialUser: user)

        do {
            try await router.deleteAccount(obtainAppleRevocation: {
                throw AuthError.userCancelled
            })
            XCTFail("Expected cancellation to propagate")
        } catch {
            XCTAssertEqual(error as? AuthError, .userCancelled)
        }

        let remaining = await auth.currentUser
        XCTAssertEqual(remaining, user)
    }

    // MARK: - Utility

    /// Polls the router's destination until the predicate matches or the
    /// timeout elapses. Avoids the flakiness of relying on a single
    /// `awaitFirstResolution()` when multiple async streams compete to
    /// produce the settled destination.
    private func waitFor(
        router: AppRouter,
        timeout: Duration = .seconds(2),
        _ predicate: @MainActor (RootDestination) -> Bool
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while ContinuousClock.now < deadline {
            if predicate(router.destination) { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Router destination did not satisfy predicate within \(timeout). Last destination: \(router.destination)")
    }
}

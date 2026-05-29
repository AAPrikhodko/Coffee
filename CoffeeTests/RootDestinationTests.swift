import XCTest
@testable import Coffee

final class RootDestinationTests: XCTestCase {

    private let user = AuthUser(id: "u1", providers: [.email])

    private func makeProfile() -> UserProfile {
        UserProfile(
            userID: "u1",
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

    // MARK: - Truth table

    func test_initializing_alwaysLaunching() {
        for welcome in [false, true] {
            for permissions in [false, true] {
                let d = RootDestination.resolve(
                    authState: .initializing,
                    hasCompletedWelcome: welcome,
                    profile: welcome ? makeProfile() : nil,
                    hasCompletedPermissions: permissions
                )
                XCTAssertEqual(d, .launching)
            }
        }
    }

    func test_signedOut_welcomeNotSeen_routesToWelcome() {
        let d = RootDestination.resolve(
            authState: .signedOut,
            hasCompletedWelcome: false,
            profile: nil,
            hasCompletedPermissions: false
        )
        XCTAssertEqual(d, .welcome)
    }

    func test_signedOut_welcomeSeen_routesToAuthentication() {
        let d = RootDestination.resolve(
            authState: .signedOut,
            hasCompletedWelcome: true,
            profile: nil,
            hasCompletedPermissions: false
        )
        XCTAssertEqual(d, .authentication)
    }

    func test_signedIn_noProfile_routesToProfileSetup() {
        let d = RootDestination.resolve(
            authState: .signedIn(user),
            hasCompletedWelcome: true,
            profile: nil,
            hasCompletedPermissions: false
        )
        XCTAssertEqual(d, .profileSetup(user))
    }

    /// C87.7 polish — while `AppRouter` is still fetching the initial
    /// profile for a returning user, `RootDestination.resolve` must keep
    /// the router on `.launching` instead of flashing `.profileSetup`.
    func test_signedIn_noProfile_initialLoadInFlight_staysOnLaunching() {
        let d = RootDestination.resolve(
            authState: .signedIn(user),
            hasCompletedWelcome: true,
            profile: nil,
            hasCompletedPermissions: false,
            isInitialProfileLoadInFlight: true
        )
        XCTAssertEqual(d, .launching)
    }

    /// Once the initial profile fetch resolves with a confirmed-nil
    /// (genuine new account), routing falls through to the wizard as
    /// normal. The in-flight flag is cleared by `handleProfileUpdate`.
    func test_signedIn_noProfile_initialLoadComplete_routesToProfileSetup() {
        let d = RootDestination.resolve(
            authState: .signedIn(user),
            hasCompletedWelcome: true,
            profile: nil,
            hasCompletedPermissions: false,
            isInitialProfileLoadInFlight: false
        )
        XCTAssertEqual(d, .profileSetup(user))
    }

    /// C87.3 polish — anonymous (guest) users with no profile yet stay on the
    /// launching splash so the `ProfileSetupView` does not flash for ~300ms
    /// while `AppRouter` auto-seeds a locale-defaulted profile.
    func test_signedIn_anonymousNoProfile_staysOnLaunching() {
        let anon = AuthUser(id: "anon1", isAnonymous: true, providers: [.anonymous])
        let d = RootDestination.resolve(
            authState: .signedIn(anon),
            hasCompletedWelcome: true,
            profile: nil,
            hasCompletedPermissions: false
        )
        XCTAssertEqual(d, .launching)
    }

    func test_signedIn_anonymousWithProfile_routesToMain() {
        let anon = AuthUser(id: "anon1", isAnonymous: true, providers: [.anonymous])
        let profile = UserProfile.anonymousDefault(userID: "anon1")
        let d = RootDestination.resolve(
            authState: .signedIn(anon),
            hasCompletedWelcome: true,
            profile: profile,
            hasCompletedPermissions: true
        )
        XCTAssertEqual(d, .main(anon, profile))
    }

    func test_signedIn_profile_permissionsPending_routesToPermissionsFlow() {
        let profile = makeProfile()
        let d = RootDestination.resolve(
            authState: .signedIn(user),
            hasCompletedWelcome: true,
            profile: profile,
            hasCompletedPermissions: false
        )
        XCTAssertEqual(d, .permissionsFlow(user, profile))
    }

    func test_signedIn_profile_permissionsDone_routesToMain() {
        let profile = makeProfile()
        let d = RootDestination.resolve(
            authState: .signedIn(user),
            hasCompletedWelcome: true,
            profile: profile,
            hasCompletedPermissions: true
        )
        XCTAssertEqual(d, .main(user, profile))
    }

    // MARK: - Derived helpers

    func test_requiresAuthUI_isTrueOnlyForWelcomeAndAuthentication() {
        XCTAssertFalse(RootDestination.launching.requiresAuthUI)
        XCTAssertTrue(RootDestination.welcome.requiresAuthUI)
        XCTAssertTrue(RootDestination.authentication.requiresAuthUI)
        XCTAssertFalse(RootDestination.profileSetup(user).requiresAuthUI)
        XCTAssertFalse(RootDestination.permissionsFlow(user, makeProfile()).requiresAuthUI)
        XCTAssertFalse(RootDestination.main(user, makeProfile()).requiresAuthUI)
    }

    func test_authenticatedUser_unwrapsInSignedInDestinations() {
        XCTAssertNil(RootDestination.launching.authenticatedUser)
        XCTAssertNil(RootDestination.welcome.authenticatedUser)
        XCTAssertNil(RootDestination.authentication.authenticatedUser)
        XCTAssertEqual(RootDestination.profileSetup(user).authenticatedUser, user)
        XCTAssertEqual(RootDestination.permissionsFlow(user, makeProfile()).authenticatedUser, user)
        XCTAssertEqual(RootDestination.main(user, makeProfile()).authenticatedUser, user)
    }

    func test_currentProfile_onlyInPermissionsAndMain() {
        let profile = makeProfile()
        XCTAssertNil(RootDestination.launching.currentProfile)
        XCTAssertNil(RootDestination.welcome.currentProfile)
        XCTAssertNil(RootDestination.authentication.currentProfile)
        XCTAssertNil(RootDestination.profileSetup(user).currentProfile)
        XCTAssertEqual(RootDestination.permissionsFlow(user, profile).currentProfile, profile)
        XCTAssertEqual(RootDestination.main(user, profile).currentProfile, profile)
    }
}

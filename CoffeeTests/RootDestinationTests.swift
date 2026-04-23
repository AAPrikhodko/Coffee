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

import XCTest
@testable import Coffee

@MainActor
final class LinkAccountViewModelTests: XCTestCase {

    // MARK: - Helpers

    private func makeServices(
        mock: AuthServiceMock,
        appleCredential: @escaping @MainActor () async throws -> ExternalCredential = {
            .apple(idToken: "token", rawNonce: "nonce", fullName: nil)
        },
        googleCredential: @escaping @MainActor () async throws -> ExternalCredential = {
            .google(idToken: "token", accessToken: "access")
        }
    ) -> GuestUpgradeServices {
        GuestUpgradeServices(
            authService: mock,
            obtainAppleCredential: appleCredential,
            obtainGoogleCredential: googleCredential
        )
    }

    private func guestMock(
        scenario: AuthServiceMock.Scenario = .success
    ) -> AuthServiceMock {
        AuthServiceMock(
            initialUser: AuthUser(
                id: "anon_1",
                isAnonymous: true,
                providers: [.anonymous]
            ),
            defaultScenario: scenario
        )
    }

    // MARK: - Validation

    func test_canSubmit_falseWithEmptyForm() {
        let vm = LinkAccountViewModel(services: makeServices(mock: guestMock()))
        XCTAssertFalse(vm.canSubmit)
    }

    func test_canSubmit_requiresMatchingConfirmation() {
        let vm = LinkAccountViewModel(services: makeServices(mock: guestMock()))
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"
        XCTAssertTrue(vm.canSubmit)

        vm.passwordConfirmation = "password2"
        XCTAssertFalse(vm.canSubmit)
    }

    /// Tapping a provider button disables the email CTA, so a slow Apple
    /// sheet cannot be raced by a second link attempt.
    func test_canSubmit_falseWhileAProviderIsInFlight() async {
        let mock = guestMock(scenario: .delayedSuccess(delay: .milliseconds(120)))
        let vm = LinkAccountViewModel(services: makeServices(mock: mock))
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"

        let task = Task { await vm.linkWithApple() }
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(vm.activeProvider, .apple)
        XCTAssertFalse(vm.canSubmit)

        await task.value
        XCTAssertNil(vm.activeProvider)
    }

    func test_linkWithEmail_surfacesFieldErrorsWithoutCallingTheService() async {
        let mock = guestMock()
        let vm = LinkAccountViewModel(services: makeServices(mock: mock))
        vm.email = "not-an-email"
        vm.password = "x"
        vm.passwordConfirmation = "y"

        await vm.linkWithEmail()

        XCTAssertNotNil(vm.emailError)
        XCTAssertNotNil(vm.passwordError)
        XCTAssertNotNil(vm.confirmationError)
        XCTAssertFalse(vm.didLink)
        let stillGuest = await mock.currentUser?.isAnonymous
        XCTAssertEqual(stillGuest, true)
    }

    // MARK: - Successful upgrade

    /// The whole point of linking rather than signing up: the uid stays put,
    /// so every record already written under `users/{uid}` keeps its owner.
    func test_linkWithEmail_preservesTheUidAndDropsGuestStatus() async {
        let mock = guestMock()
        var linked: AuthUser?
        let vm = LinkAccountViewModel(
            services: makeServices(mock: mock),
            onLinked: { linked = $0 }
        )
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"

        await vm.linkWithEmail()

        XCTAssertTrue(vm.didLink)
        XCTAssertNil(vm.failure)
        XCTAssertEqual(linked?.id, "anon_1")
        XCTAssertEqual(linked?.isAnonymous, false)
        XCTAssertEqual(linked?.email, "user@example.com")
        XCTAssertTrue(linked?.providers.contains(.email) ?? false)
        XCTAssertFalse(linked?.providers.contains(.anonymous) ?? true)
    }

    func test_linkWithEmail_clearsCredentialsOnSuccess() async {
        let vm = LinkAccountViewModel(services: makeServices(mock: guestMock()))
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"

        await vm.linkWithEmail()

        XCTAssertEqual(vm.email, "")
        XCTAssertEqual(vm.password, "")
        XCTAssertEqual(vm.passwordConfirmation, "")
    }

    func test_linkWithGoogle_preservesTheUid() async {
        let mock = guestMock()
        var linked: AuthUser?
        let vm = LinkAccountViewModel(
            services: makeServices(mock: mock),
            onLinked: { linked = $0 }
        )

        await vm.linkWithGoogle()

        XCTAssertTrue(vm.didLink)
        XCTAssertEqual(linked?.id, "anon_1")
        XCTAssertEqual(linked?.isAnonymous, false)
        XCTAssertTrue(linked?.providers.contains(.google) ?? false)
    }

    /// Apple hands the full name over with the credential, which is what
    /// lets `GuestUpgradeName` replace the "Guest" placeholder silently.
    func test_linkWithApple_carriesTheDisplayNameThrough() async {
        var components = PersonNameComponents()
        components.givenName = "Andrei"
        components.familyName = "Prikhodko"

        var linked: AuthUser?
        let vm = LinkAccountViewModel(
            services: makeServices(
                mock: guestMock(),
                appleCredential: {
                    .apple(idToken: "token", rawNonce: "nonce", fullName: components)
                }
            ),
            onLinked: { linked = $0 }
        )

        await vm.linkWithApple()

        XCTAssertEqual(linked?.displayName, "Andrei Prikhodko")
    }

    // MARK: - Failures

    func test_emailCollisionIsReportedAsTerminal() async {
        let mock = guestMock(scenario: .failure(.emailAlreadyInUse))
        let vm = LinkAccountViewModel(services: makeServices(mock: mock))
        vm.email = "taken@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"

        await vm.linkWithEmail()

        XCTAssertEqual(vm.failure, .emailAlreadyInUse)
        XCTAssertTrue(vm.failureIsTerminal)
        XCTAssertFalse(vm.didLink)
    }

    func test_networkFailureIsNotTerminal() async {
        let mock = guestMock(scenario: .failure(.networkUnavailable))
        let vm = LinkAccountViewModel(services: makeServices(mock: mock))
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"

        await vm.linkWithEmail()

        XCTAssertEqual(vm.failure, .networkUnavailable)
        XCTAssertFalse(vm.failureIsTerminal)
    }

    /// Dismissing the Apple sheet is a decision, not an error — showing a
    /// red banner for it reads as a scolding.
    func test_cancellingAProviderSheetStaysSilent() async {
        let vm = LinkAccountViewModel(
            services: makeServices(
                mock: guestMock(),
                appleCredential: { throw AuthError.userCancelled }
            )
        )

        await vm.linkWithApple()

        XCTAssertNil(vm.failure)
        XCTAssertFalse(vm.didLink)
        XCTAssertNil(vm.activeProvider)
    }

    /// A credential that fails to materialise for a real reason still has
    /// to reach the user.
    func test_credentialFailureSurfaces() async {
        let vm = LinkAccountViewModel(
            services: makeServices(
                mock: guestMock(),
                googleCredential: { throw AuthError.providerNotConfigured }
            )
        )

        await vm.linkWithGoogle()

        XCTAssertEqual(vm.failure, .providerNotConfigured)
        XCTAssertFalse(vm.didLink)
    }

    func test_dismissFailureClearsTheBanner() async {
        let mock = guestMock(scenario: .failure(.networkUnavailable))
        let vm = LinkAccountViewModel(services: makeServices(mock: mock))
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"
        await vm.linkWithEmail()
        XCTAssertNotNil(vm.failure)

        vm.dismissFailure()

        XCTAssertNil(vm.failure)
        XCTAssertNil(vm.failureMessageKey)
    }

    /// A retry after a failure must not leave the previous banner up while
    /// the second attempt is still running.
    func test_retryClearsThePreviousFailure() async {
        let mock = guestMock(scenario: .failure(.networkUnavailable))
        let vm = LinkAccountViewModel(services: makeServices(mock: mock))
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"
        await vm.linkWithEmail()
        XCTAssertEqual(vm.failure, .networkUnavailable)

        await mock.setDefaultScenario(.success)
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"
        await vm.linkWithEmail()

        XCTAssertNil(vm.failure)
        XCTAssertTrue(vm.didLink)
    }

    // MARK: - Auth stream

    /// `AccountView` stops offering the upgrade because the refreshed user
    /// arrives on the shared auth stream, not because the view model told
    /// it to. If the service stops emitting, the guest section would linger
    /// on a linked account until the next cold start.
    func test_linkingEmitsTheUpgradedUserOnTheAuthStream() async throws {
        let mock = guestMock()
        let vm = LinkAccountViewModel(services: makeServices(mock: mock))

        let stream = mock.stateStream
        var iterator = stream.makeAsyncIterator()
        // Drop the replayed current state the stream yields on attach.
        _ = await iterator.next()

        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"
        await vm.linkWithEmail()

        let next = await iterator.next()
        let state = try XCTUnwrap(next)
        XCTAssertEqual(state.user?.id, "anon_1")
        XCTAssertEqual(state.isAnonymous, false)
    }
}

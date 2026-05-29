import XCTest
@testable import Coffee

@MainActor
final class AuthFlowViewModelTests: XCTestCase {

    // MARK: - canSubmit / validation

    func test_canSubmit_falseWithEmptyForm() {
        let vm = AuthFlowViewModel(authService: AuthServiceMock())
        XCTAssertFalse(vm.canSubmit)
    }

    func test_canSubmit_trueWithValidCredentials_signIn() {
        let vm = AuthFlowViewModel(authService: AuthServiceMock())
        vm.mode = .signIn
        vm.email = "user@example.com"
        vm.password = "password1"
        XCTAssertTrue(vm.canSubmit)
    }

    func test_canSubmit_signUp_requiresMatchingConfirmation() {
        let vm = AuthFlowViewModel(authService: AuthServiceMock())
        vm.mode = .signUp
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"
        XCTAssertTrue(vm.canSubmit)

        vm.passwordConfirmation = "different2"
        XCTAssertFalse(vm.canSubmit)
    }

    func test_modeChange_clearsErrors() async {
        let mock = AuthServiceMock(defaultScenario: .failure(.wrongPassword))
        let vm = AuthFlowViewModel(authService: mock)
        vm.mode = .signIn
        vm.email = "user@example.com"
        vm.password = "password1"

        await vm.submit()
        XCTAssertEqual(vm.topLevelError, .wrongPassword)

        vm.mode = .signUp
        XCTAssertNil(vm.topLevelError)
    }

    /// C87.6 #4: switching modes also wipes the credentials so the user
    /// never sees their just-typed email/password reappear on the
    /// opposite screen.
    func test_modeChange_clearsCredentials() {
        let vm = AuthFlowViewModel(authService: AuthServiceMock())
        vm.mode = .signIn
        vm.email = "user@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"

        vm.mode = .signUp
        XCTAssertEqual(vm.email, "")
        XCTAssertEqual(vm.password, "")
        XCTAssertEqual(vm.passwordConfirmation, "")
    }

    func test_clearAuthFormState_wipesEverything() async {
        let mock = AuthServiceMock(defaultScenario: .failure(.wrongPassword))
        let vm = AuthFlowViewModel(authService: mock)
        vm.mode = .signIn
        vm.email = "user@example.com"
        vm.password = "password1"
        await vm.submit()
        XCTAssertEqual(vm.topLevelError, .wrongPassword)

        vm.clearAuthFormState()
        XCTAssertEqual(vm.email, "")
        XCTAssertEqual(vm.password, "")
        XCTAssertEqual(vm.passwordConfirmation, "")
        XCTAssertNil(vm.topLevelError)
        XCTAssertNil(vm.emailError)
        XCTAssertNil(vm.passwordError)
        XCTAssertEqual(vm.passwordResetState, .idle)
    }

    func test_editingEmail_clearsFieldError() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)
        vm.mode = .signIn
        vm.email = "not-an-email"
        vm.password = "password1"
        await vm.submit() // triggers form validation, seeds emailError
        XCTAssertNotNil(vm.emailError)

        vm.email = "user@example.com"
        XCTAssertNil(vm.emailError)
    }

    // MARK: - submit

    func test_submit_success_clearsCredentialsAndLeavesNoError() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)
        vm.mode = .signIn
        vm.email = "user@example.com"
        vm.password = "password1"

        await vm.submit()

        XCTAssertNil(vm.topLevelError)
        XCTAssertEqual(vm.password, "")
        XCTAssertEqual(vm.passwordConfirmation, "")
        XCTAssertFalse(vm.isSubmitting)
    }

    func test_submit_mapsAuthErrorToTopLevel() async {
        let mock = AuthServiceMock(defaultScenario: .failure(.emailAlreadyInUse))
        let vm = AuthFlowViewModel(authService: mock)
        vm.mode = .signUp
        vm.email = "taken@example.com"
        vm.password = "password1"
        vm.passwordConfirmation = "password1"

        await vm.submit()

        XCTAssertEqual(vm.topLevelError, .emailAlreadyInUse)
        XCTAssertFalse(vm.isSubmitting)
    }

    func test_submit_invalidForm_doesNotCallService() async {
        let mock = AuthServiceMock(defaultScenario: .failure(.wrongPassword))
        let vm = AuthFlowViewModel(authService: mock)
        vm.mode = .signIn
        vm.email = ""
        vm.password = ""

        await vm.submit()

        // Validation fails before the service is reached — top level stays nil.
        XCTAssertNil(vm.topLevelError)
        XCTAssertEqual(vm.emailError, .emailEmpty)
        XCTAssertEqual(vm.passwordError, .passwordEmpty)
    }

    // MARK: - Provider cancellations

    func test_continueWithApple_swallowsUserCancelled() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)

        await vm.continueWithApple {
            throw AuthError.userCancelled
        }

        XCTAssertNil(vm.topLevelError)
        XCTAssertNil(vm.activeProviderSubmission)
    }

    func test_continueWithGoogle_surfacesNonCancelErrors() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)

        await vm.continueWithGoogle {
            throw AuthError.unknown("boom")
        }

        XCTAssertEqual(vm.topLevelError, .unknown("boom"))
    }

    // MARK: - Password reset (C87.6)

    func test_sendPasswordReset_invalidEmail_setsFieldErrorAndStaysIdle() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)
        vm.email = "not-an-email"

        await vm.sendPasswordReset()

        XCTAssertEqual(vm.passwordResetState, .idle)
        XCTAssertNotNil(vm.emailError)
        XCTAssertFalse(vm.isSubmitting, "Forgot password must NOT touch isSubmitting (sign-in CTA flag)")
    }

    func test_sendPasswordReset_success_transitionsToSentWithEmail() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)
        vm.email = "user@example.com"

        await vm.sendPasswordReset()

        XCTAssertEqual(vm.passwordResetState, .sent(email: "user@example.com"))
        XCTAssertNil(vm.topLevelError)
        XCTAssertFalse(vm.isSubmitting)
    }

    func test_sendPasswordReset_failure_revertsToIdleAndSetsTopLevelError() async {
        let mock = AuthServiceMock()
        await mock.register(scenario: .failure(.networkUnavailable), for: .sendPasswordReset)
        let vm = AuthFlowViewModel(authService: mock)
        vm.email = "user@example.com"

        await vm.sendPasswordReset()

        XCTAssertEqual(vm.passwordResetState, .idle)
        XCTAssertEqual(vm.topLevelError, .networkUnavailable)
    }

    func test_resetPasswordResetState_clearsSent() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)
        vm.email = "user@example.com"
        await vm.sendPasswordReset()
        XCTAssertEqual(vm.passwordResetState, .sent(email: "user@example.com"))

        vm.resetPasswordResetState()
        XCTAssertEqual(vm.passwordResetState, .idle)
    }

    /// `isSubmitting` is exclusively for the sign-in / sign-up CTAs.
    /// Forgot password must drive its own flag (`passwordResetState`)
    /// so the wrong button never lights up while a reset is in flight.
    func test_sendPasswordReset_doesNotTouchIsSubmitting() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)
        vm.email = "user@example.com"
        XCTAssertFalse(vm.isSubmitting)
        await vm.sendPasswordReset()
        XCTAssertFalse(vm.isSubmitting)
    }

    // MARK: - Guest

    func test_continueAsGuest_success_leavesNoError() async {
        let mock = AuthServiceMock()
        let vm = AuthFlowViewModel(authService: mock)

        await vm.continueAsGuest()
        XCTAssertNil(vm.topLevelError)
        XCTAssertNil(vm.activeProviderSubmission)
    }
}

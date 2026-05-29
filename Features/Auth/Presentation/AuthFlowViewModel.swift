import Foundation
import Observation
import SwiftUI

/// UI-facing authentication coordinator.
///
/// Owns transient form state (email, password, etc.), validation feedback,
/// in-flight indicators, and the surfaced error banner. Delegates every
/// network operation to an injected `AuthService`.
///
/// The view model intentionally exposes *SwiftUI-shaped* types: plain
/// `String` bindings, `LocalizedStringKey` messages, and booleans that are
/// straightforward to bind into `TextField` / `Button` / `ProgressView`.
@MainActor
@Observable
public final class AuthFlowViewModel {
    // MARK: - Flow mode

    public enum Mode: Equatable {
        case signIn
        case signUp
    }

    /// State machine for the dedicated password-reset screen
    /// (`PasswordResetView`, C87.6). Lives on the VM rather than as
    /// view-local `@State` so the screen can be popped + re-pushed
    /// without losing the `.sent` confirmation; the auth-entry
    /// reappear hook clears it back to `.idle`.
    public enum PasswordResetState: Equatable, Sendable {
        case idle
        case sending
        /// Email actually sent to. We surface this back so the success
        /// card can show "We sent the link to user@…" verbatim.
        case sent(email: String)
    }

    // MARK: - Dependencies

    private let authService: AuthService

    // MARK: - Public, observable state

    public private(set) var sessionState: AuthState = .initializing

    public var mode: Mode = .signIn {
        didSet {
            // When the flow swings to a different screen (sign-in → sign-up
            // or vice versa) we reset both the validation errors and the
            // cached credentials. Otherwise the user sees stale red helpers
            // on a fresh form, or — worse — the email/password they typed
            // on the other screen carrying over (#3 / #4 from C87.6 smoke).
            if oldValue != mode {
                resetFormErrors()
                clearCredentials()
            }
        }
    }

    public var email: String = "" {
        didSet { if email != oldValue { emailError = nil } }
    }

    public var password: String = "" {
        didSet { if password != oldValue { passwordError = nil } }
    }

    public var passwordConfirmation: String = "" {
        didSet { if passwordConfirmation != oldValue { confirmationError = nil } }
    }

    public private(set) var emailError: ValidationReason?
    public private(set) var passwordError: ValidationReason?
    public private(set) var confirmationError: ValidationReason?

    public private(set) var isSubmitting: Bool = false
    public private(set) var activeProviderSubmission: AuthProvider?
    public private(set) var topLevelError: AuthError?

    /// Drives the dedicated `PasswordResetView` screen. Decoupled from
    /// `isSubmitting` so the sign-in submit button no longer pulses
    /// when the user taps "Forgot password?" (C87.6 fix — that was the
    /// visible loading-on-wrong-button bug).
    public private(set) var passwordResetState: PasswordResetState = .idle

    // MARK: - Init

    public init(authService: AuthService) {
        self.authService = authService
    }

    // MARK: - Lifecycle

    /// Starts observing the underlying auth state. Call once from the root view's
    /// `.task { await vm.start() }` modifier — it never returns under normal use.
    public func start() async {
        for await state in authService.stateStream {
            sessionState = state
        }
    }

    // MARK: - Derived state

    public var submitTitle: LocalizedStringKey {
        mode == .signIn ? "auth.action.signIn" : "auth.action.signUp"
    }

    public var canSubmit: Bool {
        guard !isSubmitting else { return false }
        guard EmailValidator.validate(email).isValid else { return false }
        guard PasswordValidator.validate(password).isValid else { return false }
        if mode == .signUp, password != passwordConfirmation { return false }
        return true
    }

    public var passwordStrength: PasswordStrength {
        PasswordValidator.strength(password)
    }

    /// True when the user has entered a password that passes the hard 6-char
    /// gate but is still weak (no length headroom, missing letter+digit mix).
    /// Sign-up shows an inline warning instead of blocking submit, see #14.
    public var shouldShowWeakPasswordWarning: Bool {
        guard mode == .signUp,
              !password.isEmpty,
              PasswordValidator.validate(password).isValid else {
            return false
        }
        return passwordStrength == .weak
    }

    // MARK: - Actions — email/password

    public func submit() async {
        guard validateForm() else { return }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let normalizedEmail = EmailValidator.normalize(email)
            switch mode {
            case .signIn:
                _ = try await authService.signInWithEmail(normalizedEmail, password: password)
            case .signUp:
                _ = try await authService.signUpWithEmail(normalizedEmail, password: password)
            }
            clearCredentials()
        } catch let error as AuthError {
            topLevelError = error
        } catch {
            topLevelError = .unknown(String(describing: error))
        }
    }

    /// Drives the password-reset screen. Validates the email, flips the
    /// `passwordResetState` machine through `.sending`, and on success
    /// settles into `.sent(email:)` so the screen can render the
    /// "Check your inbox" card. Failures land in `topLevelError` and the
    /// state machine returns to `.idle` so the user can retry.
    ///
    /// **Important:** does NOT touch `isSubmitting` (that flag drives the
    /// sign-in / sign-up submit buttons, and the early reuse of it was the
    /// cause of the loading-on-wrong-button bug surfaced in C87.6 smoke).
    public func sendPasswordReset() async {
        let validation = EmailValidator.validate(email)
        emailError = validation.reason
        guard validation.isValid else { return }

        let normalized = EmailValidator.normalize(email)
        passwordResetState = .sending
        do {
            try await authService.sendPasswordResetEmail(normalized)
            passwordResetState = .sent(email: normalized)
        } catch let error as AuthError {
            topLevelError = error
            passwordResetState = .idle
        } catch {
            topLevelError = .unknown(String(describing: error))
            passwordResetState = .idle
        }
    }

    /// Returns the password-reset screen to `.idle`. Called when the user
    /// dismisses the reset view (Done tap on success card, or back-pop
    /// when looking around). Without this, popping back to `signIn` and
    /// re-entering Reset would keep the `.sent` card from a previous
    /// session — confusing because the email might have been changed.
    public func resetPasswordResetState() {
        passwordResetState = .idle
    }

    // MARK: - Actions — providers

    public func continueAsGuest() async {
        await perform(.anonymous) {
            _ = try await self.authService.signInAnonymously()
        }
    }

    /// Acquires an Apple credential via the supplied closure and exchanges it
    /// for a Firebase session. The closure indirection lets us inject the real
    /// `SignInWithAppleCoordinator` in production and a stub in previews/tests.
    public func continueWithApple(
        obtainCredential: @MainActor @escaping () async throws -> ExternalCredential
    ) async {
        await performProvider(.apple) {
            let credential = try await obtainCredential()
            _ = try await self.authService.signIn(with: credential)
        }
    }

    /// Google variant — shape matches `continueWithApple(obtainCredential:)`.
    public func continueWithGoogle(
        obtainCredential: @MainActor @escaping () async throws -> ExternalCredential
    ) async {
        await performProvider(.google) {
            let credential = try await obtainCredential()
            _ = try await self.authService.signIn(with: credential)
        }
    }

    public func signOut() async {
        do {
            try await authService.signOut()
        } catch let error as AuthError {
            topLevelError = error
        } catch {
            topLevelError = .unknown(String(describing: error))
        }
    }

    public func dismissTopLevelError() {
        topLevelError = nil
    }

    /// Wipes the entire form: email, password, confirmation, all field
    /// errors, the top-level error, and the password-reset state.
    /// Called by `AuthEntryView` on its second appearance so popping
    /// back from sign-in / sign-up always lands the user on a fresh
    /// picker (#4 from the C87.6 smoke list — credentials and errors
    /// were carrying over confusingly).
    public func clearAuthFormState() {
        email = ""
        password = ""
        passwordConfirmation = ""
        resetFormErrors()
        passwordResetState = .idle
    }

    // MARK: - Private

    private func perform(_ provider: AuthProvider, _ op: @Sendable @escaping () async throws -> Void) async {
        activeProviderSubmission = provider
        defer { activeProviderSubmission = nil }
        do {
            try await op()
        } catch let error as AuthError {
            topLevelError = error
        } catch {
            topLevelError = .unknown(String(describing: error))
        }
    }

    /// Main-actor variant of `perform` used by provider flows whose operation
    /// has to run on the main actor (e.g. Apple / Google coordinators present
    /// UIKit sheets). `userCancelled` is swallowed silently so dismissing the
    /// provider sheet does not flash a banner.
    private func performProvider(
        _ provider: AuthProvider,
        _ op: @MainActor @escaping () async throws -> Void
    ) async {
        activeProviderSubmission = provider
        defer { activeProviderSubmission = nil }
        do {
            try await op()
        } catch AuthError.userCancelled {
            return
        } catch let error as AuthError {
            topLevelError = error
        } catch {
            topLevelError = .unknown(String(describing: error))
        }
    }

    @discardableResult
    private func validateForm() -> Bool {
        let emailResult = EmailValidator.validate(email)
        emailError = emailResult.reason

        let passwordResult = PasswordValidator.validate(password)
        passwordError = passwordResult.reason

        if mode == .signUp {
            let match = PasswordValidator.matches(password, confirmation: passwordConfirmation)
            confirmationError = match.reason
        } else {
            confirmationError = nil
        }

        return emailError == nil && passwordError == nil && confirmationError == nil
    }

    private func resetFormErrors() {
        emailError = nil
        passwordError = nil
        confirmationError = nil
        topLevelError = nil
    }

    private func clearCredentials() {
        // C87.6: also wipe email so back-pop from sign-in to entry,
        // followed by sign-up, doesn't leak credentials between modes.
        email = ""
        password = ""
        passwordConfirmation = ""
    }
}

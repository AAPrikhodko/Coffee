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

    // MARK: - Dependencies

    private let authService: AuthService

    // MARK: - Public, observable state

    public private(set) var sessionState: AuthState = .initializing

    public var mode: Mode = .signIn {
        didSet { if oldValue != mode { resetFormErrors() } }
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

    /// `true` while `lookupEmail()` is probing the backend. Mirrors
    /// `isSubmitting` shape so the lookup screen can drive the same loading
    /// affordance as the sign-in / sign-up forms.
    public private(set) var isLookingUpEmail: Bool = false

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

    /// Asks the backend whether `email` is already registered and returns the
    /// route the caller should push: `.signIn` for known accounts, `.signUp`
    /// for unknown ones, `nil` when the email failed validation (in which
    /// case `emailError` is populated and the caller should leave the user
    /// on the lookup screen). Network failures surface through
    /// `topLevelError` and also return `nil`.
    ///
    /// Email Enumeration Protection (Console-side) makes Firebase report
    /// every email as unknown — when the user lands on the resulting sign-up
    /// form and the backend later rejects the create-user call with
    /// `emailAlreadyInUse`, the form's error banner exposes a "Sign in
    /// instead" recovery hop. C87.1 polish.
    public func lookupEmail() async -> AuthRoute? {
        let result = EmailValidator.validate(email)
        emailError = result.reason
        guard result.isValid else { return nil }

        isLookingUpEmail = true
        defer { isLookingUpEmail = false }

        do {
            let exists = try await authService.emailExists(email)
            return exists ? .signIn : .signUp
        } catch let error as AuthError {
            topLevelError = error
            return nil
        } catch {
            topLevelError = .unknown(String(describing: error))
            return nil
        }
    }

    public func sendPasswordReset() async {
        guard EmailValidator.validate(email).isValid else {
            emailError = .emailMalformed
            return
        }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await authService.sendPasswordResetEmail(EmailValidator.normalize(email))
        } catch let error as AuthError {
            topLevelError = error
        } catch {
            topLevelError = .unknown(String(describing: error))
        }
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
        password = ""
        passwordConfirmation = ""
    }
}

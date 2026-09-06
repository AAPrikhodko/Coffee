import Foundation
import Observation
import SwiftUI

/// Drives the guest-upgrade surface: attaching a real identity provider to
/// an account that so far exists only as an anonymous Firebase session.
///
/// Deliberately separate from `AuthFlowViewModel` even though the forms look
/// alike. That view model is built around a `Mode` toggle between sign-in
/// and sign-up, owns the password-reset state machine, and calls
/// `signIn…` / `signUp…` — every one of which is wrong here. Linking never
/// switches modes, has no reset flow, and must call `link…` so the uid and
/// the records hanging off it survive. Folding a third mode into that class
/// would mean three-way conditionals in `submit()`, `canSubmit`, and
/// `validateForm()` for no shared behaviour beyond field validation, which
/// is already shared through `EmailValidator` / `PasswordValidator`.
@MainActor
@Observable
public final class LinkAccountViewModel {

    // MARK: - Dependencies

    private let services: GuestUpgradeServices

    // MARK: - Form state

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

    // MARK: - Submission state

    public private(set) var isSubmitting: Bool = false
    public private(set) var activeProvider: AuthProvider?
    public private(set) var failure: AuthError?
    /// The upgraded account, once a link resolves.
    ///
    /// Published rather than delivered through a completion closure so the
    /// host view can react with `.onChange` and read its own current state
    /// at that moment. A closure handed over at construction time would
    /// capture whatever `profile` looked like when the view was first built,
    /// which is the wrong value to reconcile a name against.
    public private(set) var linkedUser: AuthUser?

    public var didLink: Bool { linkedUser != nil }

    // MARK: - Init

    public init(services: GuestUpgradeServices) {
        self.services = services
    }

    // MARK: - Derived state

    public var passwordStrength: PasswordStrength {
        PasswordValidator.strength(password)
    }

    public var canSubmit: Bool {
        guard !isSubmitting, activeProvider == nil else { return false }
        guard EmailValidator.validate(email).isValid else { return false }
        guard PasswordValidator.validate(password).isValid else { return false }
        return password == passwordConfirmation
    }

    public var shouldShowWeakPasswordWarning: Bool {
        guard !password.isEmpty, PasswordValidator.validate(password).isValid else {
            return false
        }
        return passwordStrength == .weak
    }

    /// Localization key for the current failure, with link-specific wording
    /// substituted for the cases whose meaning changes during an upgrade.
    public var failureMessageKey: LocalizedStringKey? {
        failure.map { LocalizedStringKey(GuestUpgradeErrorCopy.messageKey(for: $0)) }
    }

    /// `true` when the failure is one the user cannot resolve by editing the
    /// form — the view swaps the inline banner for a "use another way" hint.
    public var failureIsTerminal: Bool {
        switch failure {
        case .emailAlreadyInUse, .accountExistsWithDifferentCredential: return true
        default: return false
        }
    }

    // MARK: - Actions

    public func linkWithEmail() async {
        guard validateForm() else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        await run {
            try await self.services.authService.linkEmail(
                EmailValidator.normalize(self.email),
                password: self.password
            )
        }
    }

    public func linkWithApple() async {
        await runProvider(.apple) {
            let credential = try await self.services.obtainAppleCredential()
            return try await self.services.authService.link(with: credential)
        }
    }

    public func linkWithGoogle() async {
        await runProvider(.google) {
            let credential = try await self.services.obtainGoogleCredential()
            return try await self.services.authService.link(with: credential)
        }
    }

    public func dismissFailure() {
        failure = nil
    }

    // MARK: - Private

    private func run(_ op: @MainActor () async throws -> AuthUser) async {
        failure = nil
        do {
            let user = try await op()
            clearCredentials()
            linkedUser = user
        } catch let error as AuthError {
            failure = error
        } catch {
            failure = .unknown(String(describing: error))
        }
    }

    /// Provider variant. `userCancelled` stays silent — dismissing the Apple
    /// or Google sheet is a decision, not an error, and flashing a red
    /// banner at someone who just changed their mind reads as a scolding.
    private func runProvider(
        _ provider: AuthProvider,
        _ op: @MainActor () async throws -> AuthUser
    ) async {
        activeProvider = provider
        defer { activeProvider = nil }
        failure = nil
        do {
            let user = try await op()
            clearCredentials()
            linkedUser = user
        } catch AuthError.userCancelled {
            return
        } catch let error as AuthError {
            failure = error
        } catch {
            failure = .unknown(String(describing: error))
        }
    }

    @discardableResult
    private func validateForm() -> Bool {
        emailError = EmailValidator.validate(email).reason
        passwordError = PasswordValidator.validate(password).reason
        confirmationError = PasswordValidator
            .matches(password, confirmation: passwordConfirmation)
            .reason
        return emailError == nil && passwordError == nil && confirmationError == nil
    }

    private func clearCredentials() {
        email = ""
        password = ""
        passwordConfirmation = ""
    }
}

// MARK: - Dependency bundle

/// Collaborators the guest-upgrade surface needs.
///
/// `AccountView` sits four levels below `RootView`, and none of the views in
/// between (`MainTabView`, `SettingsTabView`, `HomeView`) have any use for
/// an auth service or the provider coordinators. Bundling the three keeps
/// each of those constructors one parameter wider instead of three, the same
/// trade `HomeAddRecordServices` makes for the AddRecord dependencies.
///
/// The credential providers are closures rather than the coordinator types
/// so previews and tests can hand over a canned `ExternalCredential` without
/// touching `ASAuthorizationController` or the Google SDK.
@MainActor
public struct GuestUpgradeServices {
    public let authService: any AuthService
    public let obtainAppleCredential: @MainActor () async throws -> ExternalCredential
    public let obtainGoogleCredential: @MainActor () async throws -> ExternalCredential

    public init(
        authService: any AuthService,
        obtainAppleCredential: @escaping @MainActor () async throws -> ExternalCredential,
        obtainGoogleCredential: @escaping @MainActor () async throws -> ExternalCredential
    ) {
        self.authService = authService
        self.obtainAppleCredential = obtainAppleCredential
        self.obtainGoogleCredential = obtainGoogleCredential
    }
}

import Foundation
import AuthenticationServices
import UIKit

/// Drives the Sign in with Apple sheet and returns an `ExternalCredential`.
///
/// Wraps `ASAuthorizationController`'s delegate-based API in an `async throws`
/// surface so callers (view or view model) can `await coordinator.requestCredential()`
/// and get either a credential they can hand to `FirebaseAuthService.signIn(with:)`
/// or a domain `AuthError` they can surface to the user.
///
/// Nonce handling: we generate a random raw nonce per request, send its SHA-256
/// hash to Apple in `ASAuthorizationAppleIDRequest.nonce`, and keep the raw
/// value to forward to Firebase in `ExternalCredential.apple(...)`. Apple + Firebase
/// use this round-trip to rule out replay attacks.
///
/// Isolation: the class is `@MainActor` because `ASAuthorizationController` must
/// be driven from the main thread and presentation depends on a `UIWindow`
/// anchor, which we discover lazily from the active scene.
@MainActor
public final class SignInWithAppleCoordinator: NSObject {

    // MARK: - State

    private var pendingContinuation: CheckedContinuation<Authorization, Error>?
    private var pendingRawNonce: String?

    private struct Authorization {
        let credential: ExternalCredential
        let authorizationCode: String?
    }

    // MARK: - API

    public override init() {
        super.init()
    }

    /// Presents the Sign in with Apple sheet and returns the resulting
    /// credential on success. Throws:
    /// - `AuthError.userCancelled` if the user dismisses the sheet.
    /// - `AuthError.missingCredential` if Apple returned an unexpected shape
    ///   (e.g. missing identity token — should never happen under normal use).
    /// - `AuthError.unknown(_)` for any other `ASAuthorizationError`.
    public func requestCredential() async throws -> ExternalCredential {
        try await authorize().credential
    }

    /// Same prompt as `requestCredential()`, for account deletion: also
    /// returns the one-shot authorization code Firebase needs to revoke
    /// the Apple token.
    public func requestRevocation() async throws -> AppleAccountRevocation {
        let authorization = try await authorize()
        guard let code = authorization.authorizationCode else {
            throw AuthError.missingCredential
        }
        return AppleAccountRevocation(
            credential: authorization.credential,
            authorizationCode: code
        )
    }

    private func authorize() async throws -> Authorization {
        if pendingContinuation != nil {
            // Concurrent call guard — the UI should not allow two presentations,
            // but defensive cancellation is cheaper than a crash.
            throw AuthError.userCancelled
        }

        let rawNonce = AuthNonceGenerator.randomNonceString()
        pendingRawNonce = rawNonce

        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = AuthNonceGenerator.sha256(rawNonce)

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self

        return try await withCheckedThrowingContinuation { continuation in
            self.pendingContinuation = continuation
            controller.performRequests()
        }
    }

    // MARK: - Helpers

    private func resolve(_ authorization: Authorization) {
        let continuation = pendingContinuation
        pendingContinuation = nil
        pendingRawNonce = nil
        continuation?.resume(returning: authorization)
    }

    private func fail(_ error: Error) {
        let continuation = pendingContinuation
        pendingContinuation = nil
        pendingRawNonce = nil
        continuation?.resume(throwing: error)
    }

    private static func topWindow() -> ASPresentationAnchor {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene,
                  scene.activationState == .foregroundActive else {
                continue
            }
            if let keyWindow = windowScene.windows.first(where: \.isKeyWindow) {
                return keyWindow
            }
            if let first = windowScene.windows.first {
                return first
            }
        }
        return ASPresentationAnchor()
    }
}

// MARK: - ASAuthorizationControllerDelegate

extension SignInWithAppleCoordinator: ASAuthorizationControllerDelegate {
    public nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        Task { @MainActor in
            guard let appleCredential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                self.fail(AuthError.missingCredential)
                return
            }
            guard let identityTokenData = appleCredential.identityToken,
                  let idToken = String(data: identityTokenData, encoding: .utf8),
                  let rawNonce = self.pendingRawNonce else {
                self.fail(AuthError.missingCredential)
                return
            }

            let external = ExternalCredential.apple(
                idToken: idToken,
                rawNonce: rawNonce,
                fullName: appleCredential.fullName
            )
            let code = appleCredential.authorizationCode
                .flatMap { String(data: $0, encoding: .utf8) }
            self.resolve(Authorization(credential: external, authorizationCode: code))
        }
    }

    public nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        Task { @MainActor in
            #if DEBUG
            let nsError = error as NSError
            print("[SignInWithApple] authorizationController failed: domain=\(nsError.domain) code=\(nsError.code) desc=\(error.localizedDescription)")
            #endif

            if let authError = error as? ASAuthorizationError {
                // Codes below all mean "no credential was produced, and nothing
                // was done on the server side" — treat them as user cancellation
                // so we do not flash a banner for benign outcomes (sheet
                // dismissal, missing iCloud sign-in, simulator limitation, etc.).
                switch authError.code {
                case .canceled, .notHandled, .notInteractive, .unknown:
                    self.fail(AuthError.userCancelled)
                default:
                    self.fail(AuthError.unknown("ASAuthorizationError.\(authError.code.rawValue)"))
                }
            } else {
                self.fail(AuthError.unknown(error.localizedDescription))
            }
        }
    }
}

// MARK: - ASAuthorizationControllerPresentationContextProviding

extension SignInWithAppleCoordinator: ASAuthorizationControllerPresentationContextProviding {
    public nonisolated func presentationAnchor(
        for controller: ASAuthorizationController
    ) -> ASPresentationAnchor {
        MainActor.assumeIsolated { Self.topWindow() }
    }
}

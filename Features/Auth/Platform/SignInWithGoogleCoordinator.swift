import Foundation
import UIKit
import GoogleSignIn

/// Drives Google's sign-in sheet (via `GIDSignIn`) and returns an
/// `ExternalCredential` ready to pass to `FirebaseAuthService.signIn(with:)`.
///
/// Configuration source of truth: `GoogleService-Info.plist` → `CLIENT_ID`.
/// That avoids duplicating IDs in `Info.plist` and keeps the SDK consistent
/// with Firebase's other services that already read the same file.
///
/// Isolation: `@MainActor` because `GIDSignIn` must be presented from a
/// `UIViewController`, which we discover from the active window scene.
@MainActor
public final class SignInWithGoogleCoordinator {

    // MARK: - Errors

    private enum ConfigurationError: Error {
        case missingPlist
        case missingClientID
    }

    // MARK: - State

    private let clientID: String

    // MARK: - API

    /// Creates a coordinator configured from `GoogleService-Info.plist`.
    /// Throws `AuthError.providerNotConfigured` if the file or `CLIENT_ID`
    /// is missing — signalling a project-level misconfiguration, not a
    /// runtime failure worth retrying.
    public init() throws {
        do {
            self.clientID = try Self.readClientID()
        } catch {
            throw AuthError.providerNotConfigured
        }

        // Idempotent — safe to set on every coordinator construction.
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: self.clientID)
    }

    /// Presents Google's sign-in sheet and returns the resulting credential.
    /// Throws:
    /// - `AuthError.userCancelled` if the user dismisses the sheet.
    /// - `AuthError.missingCredential` if Google did not return an id token.
    /// - `AuthError.unknown(_)` for any other failure, including presentation
    ///   anchor lookup errors.
    public func requestCredential() async throws -> ExternalCredential {
        guard let presenter = Self.topViewController() else {
            throw AuthError.unknown("no presenting view controller")
        }

        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else {
                throw AuthError.missingCredential
            }
            return ExternalCredential.google(
                idToken: idToken,
                accessToken: result.user.accessToken.tokenString
            )
        } catch let error as AuthError {
            throw error
        } catch {
            #if DEBUG
            let nsError = error as NSError
            print("[SignInWithGoogle] signIn failed: domain=\(nsError.domain) code=\(nsError.code) desc=\(error.localizedDescription)")
            #endif

            if Self.isCancellation(error) {
                throw AuthError.userCancelled
            }
            throw AuthError.unknown(error.localizedDescription)
        }
    }

    /// Returns `true` if the error signals that the user dismissed the sheet.
    ///
    /// Defensive against Swift bridging quirks: neither `kGIDSignInErrorDomain`
    /// as a string constant nor `GIDSignInError.canceled` are reliably
    /// imported across SDK versions, so we match by domain substring +
    /// raw code (`-5`, declared in `GIDSignIn.h`). That is stable across
    /// Obj-C / Swift bridging paths.
    private static func isCancellation(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain.contains("GIDSignIn") else { return false }
        return ns.code == -5  // GIDSignInErrorCodeCanceled
    }

    // MARK: - Helpers

    private static func readClientID() throws -> String {
        guard let url = Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw ConfigurationError.missingPlist
        }
        guard let clientID = plist["CLIENT_ID"] as? String, !clientID.isEmpty else {
            throw ConfigurationError.missingClientID
        }
        return clientID
    }

    /// Walks the active foreground scene to find the top-most presented view
    /// controller. Google's SDK requires a concrete presenter; SwiftUI does
    /// not expose one directly, so we bridge via `UIApplication`.
    private static func topViewController() -> UIViewController? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene,
                  scene.activationState == .foregroundActive else {
                continue
            }
            if let keyWindow = windowScene.windows.first(where: \.isKeyWindow) ?? windowScene.windows.first,
               let root = keyWindow.rootViewController {
                return topMost(of: root)
            }
        }
        return nil
    }

    private static func topMost(of root: UIViewController) -> UIViewController {
        if let presented = root.presentedViewController {
            return topMost(of: presented)
        }
        if let nav = root as? UINavigationController, let visible = nav.visibleViewController {
            return topMost(of: visible)
        }
        if let tab = root as? UITabBarController, let selected = tab.selectedViewController {
            return topMost(of: selected)
        }
        return root
    }
}

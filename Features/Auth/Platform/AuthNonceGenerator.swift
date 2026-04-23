import Foundation
import CryptoKit
import Security

/// Cryptographic helpers for Sign in with Apple.
///
/// Apple's flow requires the app to generate a random nonce, SHA-256 it,
/// send the *hashed* value to Apple, then forward the *raw* nonce to
/// Firebase along with the identity token. Firebase verifies that the
/// two match so replay attacks against a stolen identity token are not
/// possible. See:
/// https://firebase.google.com/docs/auth/ios/apple#sign_in_with_apple_and_authenticate_with_firebase
enum AuthNonceGenerator {
    /// Length of the raw nonce recommended by Apple's sample code.
    static let defaultLength = 32

    /// Produces a random `[A-Za-z0-9\-\._]` string suitable as a nonce.
    /// Uses `SecRandomCopyBytes` so the randomness is cryptographically
    /// sound — do not replace with `Int.random(...)` or friends.
    static func randomNonceString(length: Int = defaultLength) -> String {
        precondition(length > 0)
        let charset: [Character] = Array(
            "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._"
        )

        var result = ""
        var remaining = length

        while remaining > 0 {
            var randoms = [UInt8](repeating: 0, count: 16)
            let status = SecRandomCopyBytes(kSecRandomDefault, randoms.count, &randoms)
            guard status == errSecSuccess else {
                preconditionFailure(
                    "SecRandomCopyBytes failed with OSStatus \(status) — the host device is in an unrecoverable state."
                )
            }

            for random in randoms where remaining > 0 {
                if random < charset.count {
                    result.append(charset[Int(random)])
                    remaining -= 1
                }
            }
        }
        return result
    }

    /// Hex-encoded SHA-256 digest of `input`. Used as `request.nonce` on the
    /// Apple authorization request so that Apple signs the *hashed* value.
    static func sha256(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

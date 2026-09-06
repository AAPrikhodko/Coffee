import XCTest
@testable import Coffee

final class GuestUpgradeErrorCopyTests: XCTestCase {

    /// Both Firebase collision codes land on `.accountExistsWithDifferentCredential`
    /// or `.emailAlreadyInUse`, and during an upgrade both mean the same
    /// thing: the target account exists and the guest's records will not
    /// follow them into it.
    func test_collisionsGetLinkSpecificCopy() {
        XCTAssertEqual(
            GuestUpgradeErrorCopy.messageKey(for: .emailAlreadyInUse),
            "account.link.error.alreadyTaken"
        )
        XCTAssertEqual(
            GuestUpgradeErrorCopy.messageKey(for: .accountExistsWithDifferentCredential),
            "account.link.error.alreadyTaken"
        )
    }

    /// The shared copy tells the user to sign out and back in, which a
    /// guest cannot do without losing everything.
    func test_staleSessionAvoidsTheSignOutInstruction() {
        XCTAssertEqual(
            GuestUpgradeErrorCopy.messageKey(for: .requiresRecentLogin),
            "account.link.error.staleSession"
        )
        XCTAssertNotEqual(
            GuestUpgradeErrorCopy.messageKey(for: .requiresRecentLogin),
            AuthError.requiresRecentLogin.messageKeyString
        )
    }

    func test_everythingElseFallsThroughToSharedCopy() {
        let untouched: [AuthError] = [
            .invalidEmail, .weakPassword, .wrongPassword, .userNotFound,
            .accountDisabled, .tooManyRequests, .networkUnavailable,
            .userCancelled, .providerNotConfigured, .missingCredential,
            .invalidVerificationCode, .unknown("boom")
        ]
        for error in untouched {
            XCTAssertEqual(
                GuestUpgradeErrorCopy.messageKey(for: error),
                error.messageKeyString,
                "\(error) should reuse the shared auth copy"
            )
        }
    }

    /// `messageKey` is the rendering path and `messageKeyString` the one we
    /// can assert on; they must not drift apart.
    func test_messageKeyStringMatchesTheRenderedKey() {
        let cases: [(AuthError, String)] = [
            (.invalidEmail, "auth.error.invalidEmail"),
            (.emailAlreadyInUse, "auth.error.emailAlreadyInUse"),
            (.accountExistsWithDifferentCredential,
             "auth.error.accountExistsWithDifferentCredential"),
            (.unknown("x"), "auth.error.unknown")
        ]
        for (error, expected) in cases {
            XCTAssertEqual(error.messageKeyString, expected)
        }
    }
}

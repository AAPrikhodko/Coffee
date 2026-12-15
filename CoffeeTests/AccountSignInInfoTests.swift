import SwiftUI
import XCTest
@testable import Coffee

/// Account screen's sign-in section (2026-12-15).
final class AccountSignInInfoTests: XCTestCase {

    func testMethodPrefersAppleThenGoogleThenEmail() {
        XCTAssertEqual(AccountSignInInfo.methodKey(for: [.email, .apple]), "account.signIn.provider.apple")
        XCTAssertEqual(AccountSignInInfo.methodKey(for: [.email, .google]), "account.signIn.provider.google")
        XCTAssertEqual(AccountSignInInfo.methodKey(for: [.email]), "account.signIn.provider.email")
        XCTAssertNil(AccountSignInInfo.methodKey(for: [.anonymous]))
        XCTAssertNil(AccountSignInInfo.methodKey(for: []))
    }

    func testHiddenAppleEmail() {
        XCTAssertTrue(AccountSignInInfo.isHiddenAppleEmail("abc123@PrivateRelay.AppleID.com"))
        XCTAssertFalse(AccountSignInInfo.isHiddenAppleEmail("andrei@example.com"))
    }
}

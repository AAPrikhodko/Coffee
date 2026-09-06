import XCTest
@testable import Coffee

/// Tests for `AppLinks` (Phase 7 / C79) — the placeholder
/// constants surfaced by Settings → About.
///
/// Constants are forced (`URL(string:)!`) so a typo would crash
/// at first call. These tests trip on the same typo at test time
/// and explain the failure clearly, rather than letting the user
/// ride into a runtime crash.
///
/// We don't assert the hostnames themselves — those can change
/// without breaking anything, and one of them (the App Store
/// product id) is still a placeholder. We
/// just verify they parse and have the expected shape so any
/// later swap to real URLs is a one-line edit that this suite
/// re-validates.
final class AppLinksTests: XCTestCase {

    func test_privacyPolicyURL_isValidHTTPS() {
        XCTAssertEqual(AppLinks.privacyPolicy.scheme, "https")
        XCTAssertNotNil(AppLinks.privacyPolicy.host)
    }

    func test_termsOfServiceURL_isValidHTTPS() {
        XCTAssertEqual(AppLinks.termsOfService.scheme, "https")
        XCTAssertNotNil(AppLinks.termsOfService.host)
    }

    func test_supportMailto_buildsValidMailtoURL() {
        let url = AppLinks.supportMailto(subject: "Hi there")
        XCTAssertEqual(url.scheme, "mailto")
        XCTAssertTrue(
            url.absoluteString.contains(AppLinks.supportEmail),
            "mailto URL should contain the support email; got \(url.absoluteString)"
        )
        XCTAssertTrue(
            url.absoluteString.contains("subject="),
            "mailto URL should carry a subject query item; got \(url.absoluteString)"
        )
    }

    func test_supportMailto_percentEncodesSpacesInSubject() {
        let url = AppLinks.supportMailto(subject: "Coffee · v1.0 · Support")
        // RFC 6068 mailto URLs accept `%20` for spaces;
        // `URLComponents` emits this form for safe interop with
        // Mail.app and third-party mail clients.
        XCTAssertTrue(
            url.absoluteString.contains("%20"),
            "subject with spaces should be percent-encoded; got \(url.absoluteString)"
        )
    }

    func test_appStoreProductURL_pointsToAppStore() {
        XCTAssertEqual(AppLinks.appStoreProductURL.host, "apps.apple.com")
    }

    func test_appStoreWriteReviewURL_includesActionParameter() {
        XCTAssertTrue(
            AppLinks.appStoreWriteReviewURL.absoluteString.contains("action=write-review"),
            "write-review URL must carry the action query for Apple's deep link to land on the review composer"
        )
    }
}

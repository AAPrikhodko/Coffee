import XCTest
@testable import Coffee

/// Tests for `LegalCopy` (Phase 8.5 / C87.4) — the helper that turns a
/// localized markdown template + `AppLinks` URLs into an
/// `AttributedString` with clickable Terms / Privacy links.
///
/// The unit under test is the pure `attributedString(template:terms:privacy:)`
/// overload — bundle-lookup is exercised separately by relying on the
/// real `AppLinks` constants and verifying the URL runs land in the
/// resulting attributed string.
final class LegalCopyTests: XCTestCase {

    // MARK: - Pure template path

    func test_template_substitutesURLs_andYieldsTwoLinkRuns() throws {
        let terms = URL(string: "https://example.com/t")!
        let privacy = URL(string: "https://example.com/p")!
        let template = "By X you agree to [Terms](%1$@) and [Privacy](%2$@)."

        let attributed = LegalCopy.attributedString(
            template: template,
            terms: terms,
            privacy: privacy
        )

        let urls = collectLinkURLs(from: attributed)
        XCTAssertEqual(urls, [terms, privacy], "Terms must come first, Privacy second — positional placeholder contract")
    }

    func test_template_substitutionPreservesMarkdownLabels() throws {
        let terms = URL(string: "https://t")!
        let privacy = URL(string: "https://p")!
        let template = "I accept [Terms of Service](%1$@) and [Privacy Policy](%2$@)."

        let attributed = LegalCopy.attributedString(
            template: template,
            terms: terms,
            privacy: privacy
        )

        // Plain string drops markdown brackets but keeps the visible labels intact.
        let plain = String(attributed.characters)
        XCTAssertEqual(plain, "I accept Terms of Service and Privacy Policy.")
    }

    func test_template_brokenMarkdown_fallsBackToPlainText() throws {
        // Translator typo: missing closing bracket. AttributedString markdown
        // parser must not crash the auth screen — fall back to plain text
        // (links lost, copy still readable).
        let template = "Broken [Terms(%1$@) and [Privacy](%2$@)."
        let terms = URL(string: "https://example.com/t")!
        let privacy = URL(string: "https://example.com/p")!

        let attributed = LegalCopy.attributedString(
            template: template,
            terms: terms,
            privacy: privacy
        )

        // We don't assert on link count here — the markdown parser is
        // lenient and may recover one of them. We just guarantee it
        // doesn't throw and yields *some* attributed string.
        let plain = String(attributed.characters)
        XCTAssertFalse(plain.isEmpty)
    }

    // MARK: - Bundle-lookup path

    func test_authEntryLegalKey_resolvesWithAppLinksURLs() throws {
        let attributed = LegalCopy.attributedString(forKey: "auth.entry.legal")
        let urls = collectLinkURLs(from: attributed)
        XCTAssertEqual(
            urls,
            [AppLinks.termsOfService, AppLinks.privacyPolicy],
            "auth.entry.legal must inject AppLinks URLs (Terms first, Privacy second) — drift = silent App Store Review failure"
        )
    }

    func test_profileConsentKey_resolvesWithAppLinksURLs() throws {
        let attributed = LegalCopy.attributedString(forKey: "profile.consent.text")
        let urls = collectLinkURLs(from: attributed)
        XCTAssertEqual(
            urls,
            [AppLinks.termsOfService, AppLinks.privacyPolicy],
            "profile.consent.text must inject AppLinks URLs — fixes the historical drift between coffee-app.example.com and example.com/coffee placeholders"
        )
    }

    // MARK: - Helpers

    /// Walks the runs of an `AttributedString` and collects every URL
    /// attribute in order. Order matters — the legal sentences always
    /// list Terms before Privacy, and a swap would route users to the
    /// wrong document.
    private func collectLinkURLs(from attributed: AttributedString) -> [URL] {
        var urls: [URL] = []
        for run in attributed.runs {
            if let link = run.link {
                urls.append(link)
            }
        }
        return urls
    }
}

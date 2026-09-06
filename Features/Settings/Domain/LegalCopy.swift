import Foundation

/// Small helper that turns a localized markdown template + the canonical
/// `AppLinks` URLs into an `AttributedString` ready for `Text(...)`.
///
/// **Why this lives next to `AppLinks` and not in DesignSystem:**
/// the only reason this exists is to keep the legal copy that gates
/// account creation (consent on `ProfileStepConsent`, implicit consent
/// on `AuthEntryView`) pointing at the same URLs that Settings → About
/// surfaces. If we kept the markdown URLs hardcoded inside
/// `Localizable.xcstrings` (the previous pattern) they could drift
/// silently from `AppLinks.privacyPolicy` / `.termsOfService` — exactly
/// the bug `auth-entry-legal-clickable-links` debt called out
/// (`profile.consent.text` used `coffee-app.example.com/...` while
/// `AppLinks` already pointed at `example.com/coffee/...`).
///
/// Single source of truth via `AppLinks`, single rendering helper.
/// This paid off in Phase 9: pointing the app at the real
/// `geolocoffee.com` pages was an edit to `AppLinks` alone.
///
/// **Markdown contract:** templates must contain exactly two positional
/// format specifiers `%1$@` and `%2$@`, used as the URL targets of two
/// markdown links. By convention this helper passes Terms first, then
/// Privacy — matching the order both legal sentences use ("Terms ... and
/// Privacy ..."). Different locales can re-arrange the link labels but
/// must keep the positional argument order consistent so neither URL
/// gets mis-routed.
///
/// **Failure mode:** if `AttributedString(markdown:)` parsing fails (e.g.
/// a translator broke the markdown brackets), we fall back to a plain
/// `AttributedString(formatted)` — text still reads, links just become
/// regular text. Better than crashing the auth screen on a typo.
public enum LegalCopy {

    /// Renders a localized legal sentence (looked up by key) as an
    /// `AttributedString` with inline links to Terms and Privacy.
    ///
    /// - Parameters:
    ///   - key: A `Localizable.xcstrings` key whose value is a markdown
    ///     template containing `[label](%1$@)` for Terms and
    ///     `[label](%2$@)` for Privacy. Lookup uses `NSLocalizedString`
    ///     against the main bundle so the resolved value tracks the
    ///     user's preferred language at runtime.
    ///   - terms: URL to substitute into `%1$@`. Defaults to
    ///     `AppLinks.termsOfService`.
    ///   - privacy: URL to substitute into `%2$@`. Defaults to
    ///     `AppLinks.privacyPolicy`.
    /// - Returns: `AttributedString` ready to render via `Text(...)`.
    ///   Apply `.tint(...)` on the `Text` to recolour the link runs.
    public static func attributedString(
        forKey key: String,
        terms: URL = AppLinks.termsOfService,
        privacy: URL = AppLinks.privacyPolicy
    ) -> AttributedString {
        let template = NSLocalizedString(key, comment: "")
        return attributedString(
            template: template,
            terms: terms,
            privacy: privacy
        )
    }

    /// Pure variant that accepts the raw template directly. Used by tests
    /// (so they don't need to write `Localizable.xcstrings` fixtures) and
    /// by the lookup-based overload above.
    static func attributedString(
        template: String,
        terms: URL,
        privacy: URL
    ) -> AttributedString {
        let formatted = String(
            format: template,
            terms.absoluteString,
            privacy.absoluteString
        )
        return (try? AttributedString(
            markdown: formatted,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(formatted)
    }
}

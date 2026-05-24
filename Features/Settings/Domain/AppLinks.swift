import Foundation

/// Static placeholders for the external links Settings → About surfaces
/// to the user (Privacy, Terms, Contact, App Store rating).
///
/// **Status — placeholders only.** The actual legal pages and the
/// support email aren't authored / hosted yet (tracked in
/// `docs/phase-status.md` → `phase10-legal-content-and-hosting`).
/// Before App Store submission (Phase 10 release prep) the constants
/// below get swapped to real URLs in this single file — every call
/// site reads through `AppLinks.x` so there's no scatter to chase.
///
/// **Why a flat enum and not a struct + injection?** The links are
/// build-time invariants, identical across all users, and read by
/// presentation only (no policy-driven branching, no per-user
/// substitution). Threading a `LinksProvider` through the view tree
/// for what amounts to four `let` bindings is over-engineering.
/// When real Phase 10 needs (locale-resolved policy URLs, e.g. a
/// localized privacy page per locale) land, this enum can grow a
/// `static func privacyPolicy(locale:) -> URL` overload without
/// breaking any call site that reads the plain `AppLinks.privacyPolicy`.
///
/// All URLs are forced (`URL(string:)!`) — they're literal constants
/// that compile-test verifies via the `AppLinksTests` suite (any
/// typo turns a test red, never crashes a real user).
public enum AppLinks {

    /// External web page hosting the Privacy Policy. Apple App Store
    /// review **requires** a live, working URL on submission for any
    /// app with auth + analytics + crash reporting (we have all
    /// three: Firebase Auth + Firestore reads/writes + Crashlytics).
    /// Final URL: TBD — see Phase 10 debt.
    public static let privacyPolicy: URL = URL(string: "https://example.com/coffee/privacy")!

    /// External web page hosting Terms of Service. Not strictly
    /// required by Apple at submission for a free app without
    /// in-app purchases, but **required** once Phase 10 Subscription
    /// ships (Apple's standard EULA covers paid features unless
    /// you provide your own — best practice is to provide your own
    /// once revenue surfaces). Placeholder for now.
    public static let termsOfService: URL = URL(string: "https://example.com/coffee/terms")!

    /// Contact email surfaced via `mailto:` — opens the user's
    /// default mail app pre-addressed to support. Apple's "Support
    /// URL" submission field can also point to a webpage; a plain
    /// `mailto:` is the lightest path until Phase 10. Placeholder.
    public static let supportEmail: String = "support@example.com"

    /// `mailto:` URL with the support email and a pre-filled subject
    /// line keyed off the app + version (helps support-side triage).
    /// Subject is not localized intentionally — easier for the
    /// human reading the inbox to filter on a stable string.
    public static func supportMailto(subject: String) -> URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [URLQueryItem(name: "subject", value: subject)]
        // `URLComponents` percent-encodes spaces as `%20` which is
        // fine for `mailto:` (RFC 6068). We trust the resulting
        // string; if components fail (shouldn't with a constant
        // email), fall back to a bare `mailto:` URL so the row
        // still does *something* useful.
        return components.url ?? URL(string: "mailto:\(supportEmail)")!
    }

    /// App Store product page — used by Share app (`ShareLink`) and
    /// "Rate on App Store" (`SKStoreReviewController.requestReview`
    /// is the in-app prompt; for a deep-link out-of-app rate we
    /// also keep this URL with `?action=write-review` appended).
    /// **Placeholder ID `0000000000`** — replaced post-submission
    /// when Apple assigns the actual Apple ID.
    public static let appStoreProductURL: URL =
        URL(string: "https://apps.apple.com/app/id0000000000")!

    /// Same App Store URL, deep-linked to the write-review sheet.
    /// Used as the fallback when `requestReview` is throttled by
    /// Apple's quota (3 prompts/year per user — silently no-op
    /// after that).
    public static let appStoreWriteReviewURL: URL =
        URL(string: "https://apps.apple.com/app/id0000000000?action=write-review")!
}

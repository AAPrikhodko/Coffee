import Foundation

/// Static placeholders for the external links Settings → About surfaces
/// to the user (Privacy, Terms, Contact, App Store rating).
///
/// **Status.** The legal pages and the support address are real as of
/// Phase 9; their source lives in `web/` in this repository and is
/// published to `geolocoffee.com` (see `web/README.md`). The App Store
/// product URL is still a placeholder — Apple only assigns the id
/// after the first build reaches App Store Connect.
///
/// Every call site reads through `AppLinks.x`, so a URL change is a
/// one-file edit with no scatter to chase.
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
    /// Source: `web/privacy.html`.
    public static let privacyPolicy: URL = URL(string: "https://geolocoffee.com/privacy")!

    /// External web page hosting Terms of Service. Not strictly
    /// required by Apple at submission for a free app without
    /// in-app purchases, but **required** once Phase 10 Subscription
    /// ships (Apple's standard EULA covers paid features unless
    /// you provide your own — best practice is to provide your own
    /// once revenue surfaces). Source: `web/terms.html`.
    public static let termsOfService: URL = URL(string: "https://geolocoffee.com/terms")!

    /// Contact email surfaced via `mailto:` — opens the user's
    /// default mail app pre-addressed to support. Apple's "Support
    /// URL" submission field points at `https://geolocoffee.com`,
    /// which carries the same address; in-app we use a plain
    /// `mailto:` so the row opens the user's mail client directly.
    /// Delivered by Cloudflare Email Routing — see `web/README.md`.
    public static let supportEmail: String = "support@geolocoffee.com"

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
    /// Apple ID from App Store Connect. The page only resolves once
    /// the app is live; before that the link opens "not available".
    public static let appStoreProductURL: URL =
        URL(string: "https://apps.apple.com/app/id6834105874")!

    /// Same App Store URL, deep-linked to the write-review sheet.
    /// Used as the fallback when `requestReview` is throttled by
    /// Apple's quota (3 prompts/year per user — silently no-op
    /// after that).
    public static let appStoreWriteReviewURL: URL =
        URL(string: "https://apps.apple.com/app/id6834105874?action=write-review")!

    /// The app's page in TestFlight, for testers only.
    public static let testFlightAppURL: URL =
        URL(string: "itms-beta://beta.itunes.apple.com/v1/app/6834105874")!

    /// When the TestFlight app is not installed.
    public static let testFlightWebURL: URL =
        URL(string: "https://testflight.apple.com")!
}

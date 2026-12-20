import Foundation

/// One release entry surfaced in Settings → About → Version → "What's
/// New" drill-down.
///
/// Each entry maps 1:1 to a real (or upcoming) marketing version
/// shipped to the App Store. Bug-fix point-releases ("1.0.1") only
/// get an entry if the user-facing change is worth mentioning;
/// pure infrastructure / silent crash fixes don't need a row.
///
/// ## Why a struct, not a Codable JSON resource
///
/// The changelog is **author-curated**, ships with the binary, and
/// references localised string keys (so Russian users see Russian
/// release notes). A bundled JSON would force loading + parsing +
/// crash-on-decode-failure error paths for what's a list of
/// constants the developer types directly. Plain struct in code is
/// the smallest reasonable thing.
///
/// ## Why localised string keys, not author-typed strings
///
/// Release notes are user-facing copy. Hard-coding `String(localized:)`
/// keeps them in `Localizable.xcstrings` next to every other piece
/// of UI copy, lets the existing translator workflow handle them,
/// and avoids the "English-only changelog" anti-pattern. Each entry
/// owns a `titleKey` and a list of `bulletKeys`; the view localises
/// at render time.
public struct WhatsNewEntry: Identifiable, Hashable, Sendable {

    /// Unique id — by construction the marketing version
    /// (`"1.0"`, `"1.0.1"`). Used for `ForEach` and equality.
    public let id: String

    /// Marketing version exactly as the user sees it in the
    /// Version row (Apple's `CFBundleShortVersionString`).
    /// Renders verbatim in the entry header so a user
    /// reading "1.0" here recognises it from Settings.
    public let version: String

    /// Release date — used for the secondary "Mar 2026" eyebrow
    /// in the entry header. Stored as `DateComponents` rather
    /// than `Date` so we don't accidentally bake a midnight UTC
    /// string into the binary that renders as the previous day
    /// in some timezones. View resolves to a `Date` via the
    /// gregorian calendar at render time.
    public let releaseDate: DateComponents

    /// Localised string key for the entry's headline title — a
    /// short pitch-line summarising the release ("Welcome to
    /// Coffee" for v1.0). Optional — if `nil`, the view shows
    /// only version + date + bullets.
    public let titleKey: String?

    /// Ordered localised string keys for the bullet list. Order
    /// matters: most user-impactful first. Empty list is allowed
    /// (e.g. for a pure-bug-fix release the entry can carry only
    /// a title like "Fixed a few rough edges").
    public let bulletKeys: [String]

    public init(
        id: String,
        version: String,
        releaseDate: DateComponents,
        titleKey: String?,
        bulletKeys: [String]
    ) {
        self.id = id
        self.version = version
        self.releaseDate = releaseDate
        self.titleKey = titleKey
        self.bulletKeys = bulletKeys
    }
}

/// Bundled changelog. Newest-first ordering — the view renders
/// entries in `entries` order verbatim.
///
/// **Initial state — single seed entry for v1.0** (Phase 10 release).
/// Once the first version actually ships, every subsequent release
/// adds one bullet group **at the top** of `entries`. The seed v1.0
/// entry remains at the bottom forever as the "first release"
/// marker — same convention Apple uses on App Store version history.
///
/// **Where to add a new release:** prepend a new `WhatsNewEntry` to
/// `entries` and add the corresponding strings to
/// `Localizable.xcstrings`. The view picks them up automatically.
public enum WhatsNewCatalog {

    /// Every release ever shipped. Newest-first.
    public static let entries: [WhatsNewEntry] = [
        // Month-level date; adjust if 1.0 ships in another month.
        WhatsNewEntry(
            id: "1.0",
            version: "1.0",
            releaseDate: DateComponents(year: 2026, month: 12, day: 1),
            titleKey: "settings.whatsNew.v1_0.title",
            // 2026-12-20: the first App Store version — one entry for
            // everything, the community included; no TestFlight history.
            bulletKeys: [
                "settings.whatsNew.v1_0.bullet.tracking",
                "settings.whatsNew.v1_0.bullet.feed",
                "settings.whatsNew.v1_0.bullet.wantToTry",
                "settings.whatsNew.v1_0.bullet.portrait",
                "settings.whatsNew.v1_0.bullet.achievements",
                "settings.whatsNew.v1_0.bullet.charts",
                "settings.whatsNew.v1_0.bullet.calendar",
                "settings.whatsNew.v1_0.bullet.catalogs"
            ]
        )
    ]
}

import Foundation

/// Static fallback table for `iso_a2 = "-99"` rows in Natural Earth.
///
/// Why this exists
/// ---------------
///
/// Natural Earth ships a deliberately conservative ISO column: any
/// territory whose ISO 3166-1 status is contested — Kosovo (XK
/// reserved code, not assigned), Northern Cyprus (de-facto separate
/// from CY), Somaliland (SO parent), Western Sahara (EH disputed) —
/// gets `iso_a2 = "-99"`. Apple Maps groups records under the
/// **de-facto / parent** code (a record from Pristina arrives as
/// `XK`, not `-99`); without overrides our heatmap would silently
/// fail to paint these polygons even though the underlying records
/// have valid ISO codes.
///
/// We resolve at parse time: when the loader sees `iso_a2 == "-99"`
/// (or empty), it looks up `admin` (the Natural Earth long-form
/// country name in English) in this catalogue and uses the override
/// if found.
///
/// Why a static table, not `Locale.Region`
/// ---------------------------------------
///
/// Legacy ran `Locale.Region.isoRegions.first { localizedString == name }`
/// for *every* polygon, which is O(N=~250) per lookup, locale-dependent
/// (`en_US` is hard-coded, breaking on RU/JP simulators), and *still*
/// returns nothing for `-99` rows because Locale itself doesn't know
/// "Kosovo". A static `[name: ISO]` table is O(1), locale-independent,
/// and surfaces the small set of overrides as **explicit data** that
/// reviewers can audit.
///
/// What's *not* in the table
/// -------------------------
///
/// Countries that Natural Earth already labels with a valid `iso_a2`
/// (197 of them) — those don't need an override. The table is
/// intentionally tiny so future contributors see immediately what is
/// being patched and why.
public enum ISOOverridesCatalog {

    /// Lookup table. Keys are Natural Earth's `admin` field
    /// **uppercased** for case-insensitive matching. Values are the
    /// ISO 3166-1 alpha-2 code we want the heatmap to use.
    ///
    /// Sources
    /// -------
    ///
    /// - **Kosovo (XK)** — ISO 3166-1 reserved-but-unassigned. UN
    ///   resolution 1244 status. Used by EU institutions, while Apple
    ///   Maps gives Pristina no code (checked 2026-12-22), so records
    ///   get XK from the shapes, see `CountryFallback`.
    /// - **N. Cyprus (CY)** — Northern Cyprus is de-facto separate
    ///   but ISO only assigns CY for the whole island. Apple Maps
    ///   uses CY for both. Mapping to CY keeps records reachable.
    /// - **Somaliland (SO)** — Self-declared but unrecognised. Apple
    ///   Maps uses SO. Mapping to SO matches reality of the data.
    /// - **W. Sahara (EH)** — Disputed territory; ISO assigns EH.
    ///   Natural Earth still flags as "-99" because of the dispute,
    ///   but the ISO code itself exists.
    /// - **Taiwan (TW)** — ISO assigns TW; Natural Earth historically
    ///   has flagged it `-99` for political reasons. Modern releases
    ///   sometimes ship it correctly — keeping the override is
    ///   defensive against version drift in the bundled file.
    /// - **France (FR)** / **Norway (NO)** — known Natural Earth
    ///   data quirks where the main polygon historically arrived
    ///   without ISO due to multipolygon split (overseas territories
    ///   sometimes own the official `iso_a2` slot, leaving the
    ///   mainland on `-99`). Worth defending against.
    /// - **eSwatini (SZ)** — formally renamed from Swaziland in 2018;
    ///   older NE releases write the old name in `admin`. We accept
    ///   both spellings so the heatmap works regardless of which
    ///   release the bundled file came from.
    public static let overrides: [String: String] = [
        // Disputed / unassigned by ISO
        "KOSOVO": "XK",
        "NORTHERN CYPRUS": "CY",
        "N. CYPRUS": "CY",
        "SOMALILAND": "SO",
        "WESTERN SAHARA": "EH",
        "W. SAHARA": "EH",
        // Politically-flagged but ISO-coded
        "TAIWAN": "TW",
        // Natural-Earth multipolygon quirks
        "FRANCE": "FR",
        "NORWAY": "NO",
        // Renamed (2018) — accept both spellings
        "SWAZILAND": "SZ",
        "ESWATINI": "SZ"
    ]

    /// Returns the override ISO code for a Natural Earth `admin`
    /// name, or `nil` if the catalogue has no entry. Case-insensitive.
    ///
    /// Wrapped in a function (rather than exposing the dictionary
    /// directly) so the call-site is one line and the lookup contract
    /// — case-insensitive, returns `nil` on miss — stays in one place
    /// the loader and unit tests can verify against.
    public static func iso(forNaturalEarthAdmin admin: String) -> String? {
        let key = admin
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard !key.isEmpty else { return nil }
        return overrides[key]
    }

    /// Resolves an `iso_a2` value from Natural Earth, falling back to
    /// the override catalogue when the source ISO is missing / `-99`.
    ///
    /// Decision matrix:
    /// - Valid 2-letter alpha-2 (`"DE"`, `"jp"`) → returned uppercased.
    /// - `"-99"`, empty, or `nil` → look up `admin` in overrides.
    /// - Override missing → `nil` (loader skips this polygon).
    ///
    /// Centralising the resolution keeps the loader (C61) and the
    /// unit tests (C57) using the exact same rules.
    public static func resolveISO(
        rawISO: String?,
        admin: String?
    ) -> String? {
        let trimmed = rawISO?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        if let trimmed,
           !trimmed.isEmpty,
           trimmed != "-99",
           trimmed.count == 2,
           trimmed.allSatisfy({ $0.isLetter }) {
            return trimmed
        }
        // Fall through: try to resolve via admin override.
        guard let admin else { return nil }
        return iso(forNaturalEarthAdmin: admin)
    }
}

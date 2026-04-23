import Foundation

/// Lightweight country reference entry derived from iOS' built-in
/// `Locale.Region` data. We deliberately do **not** ship `countries.json`
/// as a runtime lookup table — the file there is a 4MB GeoJSON used for
/// map rendering in Phase 2 and carries full geometry. At 233 polygons
/// that is far too expensive to decode on the user-setup path.
public struct Country: Equatable, Hashable, Sendable, Identifiable {
    /// ISO 3166-1 alpha-2 code ("US", "RU", "DE", ...). Stable primary key.
    public let code: String
    /// Localised display name for the current UI locale.
    public let displayName: String
    /// Unicode flag emoji — derived from the code's regional indicator letters.
    public let flagEmoji: String

    public var id: String { code }

    public init(code: String, displayName: String, flagEmoji: String) {
        self.code = code
        self.displayName = displayName
        self.flagEmoji = flagEmoji
    }
}

/// Reads all ISO 3166-1 alpha-2 regions from `Locale`, enriches each with a
/// flag emoji, and exposes search / auto-detect helpers.
///
/// The country list is resolved lazily once per process and cached — the
/// underlying `Locale.Region.isoRegions` query is fast, but we still avoid
/// re-running it + `localizedString(forRegionCode:)` for every picker open.
public enum CountryCatalog {

    // MARK: - Cache

    private struct Cache {
        let locale: Locale
        let countries: [Country]
        let byCode: [String: Country]
    }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cachedValue: Cache?

    // MARK: - Public API

    /// All known ISO countries, sorted by localised display name.
    public static var all: [Country] {
        ensureCache().countries
    }

    /// Looks up a country by ISO alpha-2 code. Returns `nil` for unknown codes.
    public static func find(_ code: String) -> Country? {
        ensureCache().byCode[code.uppercased()]
    }

    /// Substring search over display name. Locale-aware, diacritic-insensitive.
    public static func search(_ query: String) -> [Country] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        return all.filter {
            $0.displayName.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            || $0.code.range(of: trimmed, options: [.caseInsensitive]) != nil
        }
    }

    /// Best-guess country for the current device: uses `Locale.current.region`
    /// which respects the user's Region setting in Settings → General.
    public static func autoDetect() -> Country? {
        guard let regionCode = Locale.current.region?.identifier else { return nil }
        return find(regionCode)
    }

    /// Flag emoji for any ISO alpha-2 code. Returns an empty string for
    /// non-letter inputs so call sites never need a fallback.
    public static func flagEmoji(for code: String) -> String {
        let upper = code.uppercased()
        guard upper.count == 2 else { return "" }
        let base: UInt32 = 127_397  // 0x1F1E6 - 'A' = 127397
        var scalars = String.UnicodeScalarView()
        for char in upper.unicodeScalars {
            guard char.isASCII, char.value >= 65, char.value <= 90 else { return "" }
            if let scalar = Unicode.Scalar(base + char.value) {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    // MARK: - Private

    private static func ensureCache() -> Cache {
        cacheLock.lock()
        defer { cacheLock.unlock() }

        let current = Locale.current
        if let cached = cachedValue, cached.locale == current {
            return cached
        }

        let regions = Locale.Region.isoRegions.filter { $0.subRegions.isEmpty }
        // `isoRegions` also includes super-regions like "World (001)" and
        // continents. Filtering by "has no sub-regions" leaves only leaf
        // countries / territories, which is what the picker should show.

        var list: [Country] = []
        list.reserveCapacity(regions.count)
        for region in regions {
            let code = region.identifier
            guard code.count == 2, let localized = current.localizedString(forRegionCode: code) else {
                continue
            }
            list.append(Country(
                code: code,
                displayName: localized,
                flagEmoji: flagEmoji(for: code)
            ))
        }
        list.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }

        var byCode: [String: Country] = [:]
        byCode.reserveCapacity(list.count)
        for country in list {
            byCode[country.code] = country
        }

        let cache = Cache(locale: current, countries: list, byCode: byCode)
        cachedValue = cache
        return cache
    }
}

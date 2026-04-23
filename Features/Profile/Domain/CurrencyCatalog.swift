import Foundation

/// Lightweight currency reference entry.
///
/// Like `Country`, this is derived from iOS' built-in locale data —
/// `Locale.Currency.isoCurrencies` lists every ISO 4217 code and the
/// localised display name comes from `Locale.localizedString(forCurrencyCode:)`.
///
/// The `symbol` is whatever iOS reports (`$`, `₽`, `¥`). Falls back to
/// the three-letter code when iOS does not have a glyph.
///
/// Named `CatalogCurrency` to avoid colliding with the legacy `Model/Currency`
/// enum — that enum will be superseded in Phase 3 (FX rewrite), at which
/// point this type takes its place under the shorter name.
public struct CatalogCurrency: Equatable, Hashable, Sendable, Identifiable {
    /// ISO 4217 code ("USD", "EUR", "RUB", ...). Stable primary key.
    public let code: String
    public let displayName: String
    public let symbol: String

    public var id: String { code }

    public init(code: String, displayName: String, symbol: String) {
        self.code = code
        self.displayName = displayName
        self.symbol = symbol
    }
}

/// Resolves every ISO 4217 currency plus a curated "popular" list that is
/// shown at the top of the picker before the full searchable list kicks in.
public enum CurrencyCatalog {

    /// Top-10 popular currencies as agreed in Phase 0 (0.3.7). We hand-pick
    /// these rather than sorting by GDP or traffic so the order is stable
    /// and easy to audit. Each entry must exist in `Locale.Currency.isoCurrencies`.
    public static let popularCodes: [String] = [
        "USD", "EUR", "GBP", "JPY", "CNY",
        "RUB", "CHF", "CAD", "AUD", "INR"
    ]

    // MARK: - Cache

    private struct Cache {
        let locale: Locale
        let all: [CatalogCurrency]
        let popular: [CatalogCurrency]
        let byCode: [String: CatalogCurrency]
    }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cachedValue: Cache?

    // MARK: - Public API

    /// All known ISO 4217 currencies, sorted by localised display name.
    public static var all: [CatalogCurrency] {
        ensureCache().all
    }

    /// Hand-picked popular currencies in `popularCodes` order.
    public static var popular: [CatalogCurrency] {
        ensureCache().popular
    }

    public static func find(_ code: String) -> CatalogCurrency? {
        ensureCache().byCode[code.uppercased()]
    }

    public static func search(_ query: String) -> [CatalogCurrency] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        return all.filter {
            $0.displayName.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            || $0.code.range(of: trimmed, options: [.caseInsensitive]) != nil
            || $0.symbol.range(of: trimmed, options: [.caseInsensitive]) != nil
        }
    }

    /// Picks the typical currency for the given ISO alpha-2 country code.
    /// Uses `Locale(components:)` which iOS maintains internally.
    public static func currency(forCountry code: String) -> CatalogCurrency? {
        guard code.count == 2 else { return nil }
        let components = Locale.Components(languageCode: .english, languageRegion: .init(code))
        let locale = Locale(components: components)
        guard let currencyID = locale.currency?.identifier else { return nil }
        return find(currencyID)
    }

    // MARK: - Private

    private static func ensureCache() -> Cache {
        cacheLock.lock()
        defer { cacheLock.unlock() }

        let current = Locale.current
        if let cached = cachedValue, cached.locale == current {
            return cached
        }

        let codes = Locale.Currency.isoCurrencies.map { $0.identifier }
        var all: [CatalogCurrency] = []
        all.reserveCapacity(codes.count)
        for code in codes {
            let upper = code.uppercased()
            guard upper.count == 3 else { continue }
            let displayName = current.localizedString(forCurrencyCode: upper)
                ?? Self.fallbackName(for: upper)
            let symbol = current.currencySymbol(for: upper) ?? upper
            all.append(CatalogCurrency(code: upper, displayName: displayName, symbol: symbol))
        }
        all.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }

        var byCode: [String: CatalogCurrency] = [:]
        byCode.reserveCapacity(all.count)
        for currency in all {
            byCode[currency.code] = currency
        }

        let popular = popularCodes.compactMap { byCode[$0] }

        let cache = Cache(locale: current, all: all, popular: popular, byCode: byCode)
        cachedValue = cache
        return cache
    }

    private static func fallbackName(for code: String) -> String {
        // If iOS does not know how to localise this currency for the
        // current locale, use the code itself. Very rare — seen with a
        // handful of historical currencies.
        code
    }
}

// MARK: - Locale helper

private extension Locale {
    /// Returns the currency symbol that iOS associates with the given
    /// code for this locale's formatting. Walks through a throwaway
    /// `NumberFormatter` because `Locale` itself only knows the code of
    /// its own primary currency, not arbitrary ones.
    func currencySymbol(for code: String) -> String? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = self
        formatter.currencyCode = code
        return formatter.currencySymbol
    }
}

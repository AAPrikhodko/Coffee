import Foundation
import os

/// HTTP client + parser for `@fawazahmed0/currency-api` (jsDelivr CDN
/// primary, Cloudflare Pages fallback). The Swift mirror of
/// `functions/src/fx/currencyApi.ts` from C89 — same provider, same
/// allowlist, same response shape — moved into the iOS client during
/// C89.5 to drop the Cloud Function dependency entirely.
///
/// Why client-side, not server-side
/// --------------------------------
///
/// C89 originally introduced `currencyApi.ts` as a Cloud Function that
/// nightly-fetched rates and persisted them in `/fx/{date}` Firestore
/// docs. That architecture worked but required Firebase Blaze (paid)
/// plan — which we hit as a hard wall on first deploy attempt
/// (Artifact Registry refuses to enable on Spark plan as of late 2024).
/// At the same time iOS only consumes `latestSnapshot()`, never
/// `fetchSnapshot(forISODate:)` — so the historical archive in
/// `/fx/{date}` was infrastructure we built but never read. C89.5
/// pivots to a direct fetch: jsDelivr CDN is a public, free, edge-
/// cached endpoint that's strictly *more* reliable than our Cloud
/// Function would be (multi-region anycast, served from npm package
/// cache). UserDefaults + 24h TTL gives us the same once-a-day
/// freshness as the Cloud Function had.
///
/// Endpoints
/// ---------
///
///   - `https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/{base}.json`
///   - `https://latest.currency-api.pages.dev/v1/currencies/{base}.json` (fallback)
///
/// Both serve the same content from the same upstream. The client
/// hits jsDelivr first and falls back to Cloudflare Pages on any
/// network-class failure (DNS, TLS, non-2xx, timeout).
///
/// Wire shape (relevant fields, the upstream includes ~250 keys
/// total — crypto, precious metals, deprecated currencies — which we
/// filter out via `ActiveFiatCurrencies.codes`):
///
/// ```text
/// {
///   "date": "2026-05-29",
///   "eur": {
///     "usd": 1.1639045,
///     "rub": 82.478791,
///     "btc": 0.00001592,    ← we drop these
///     ...
///   }
/// }
/// ```
///
/// Precision
/// ---------
///
/// Rates are stored as `Decimal` on `FXSnapshot` because they multiply
/// `Money.amount` (also `Decimal`). The upstream serves JSON numbers
/// with up to 8 decimal places. We parse via `JSONSerialization`
/// (which gives `NSNumber`-typed values) and convert to `Decimal`
/// through a `String(format: "%.10g", _:)` round-trip — that yields
/// the shortest decimal representation of the underlying Double,
/// which for our rate magnitudes recovers the exact source value
/// without going through binary→decimal lossy conversion.
public protocol CurrencyAPIClient: Sendable {
    /// Fetch the latest snapshot from upstream. The returned snapshot
    /// has its `fetchedAt` set to the wall-clock instant the caller
    /// ran (not the upstream `date`, which is the banking day the
    /// rates apply to).
    ///
    /// - Parameter base: ISO 4217 base currency. Defaults to `"EUR"`
    ///   for continuity with the historic Cloud Function pipeline
    ///   (which used EUR as well — though `FXSnapshot.convert` is
    ///   base-agnostic so any base would work mathematically).
    func fetchLatest(base: String) async throws -> FXSnapshot
}

/// Errors surfaced to `RemoteFXService`. View models never see these
/// directly — they're translated into `FXServiceError` at the boundary.
public enum CurrencyAPIError: Error, Equatable, Sendable {
    /// Network unreachable, timeout, TLS failure, non-2xx status, or
    /// fallback URL also failed. Associated string is a short reason
    /// suitable for logs.
    case network(String)

    /// Body parsed as JSON but didn't match the expected shape.
    /// Associated string is the field path that failed (e.g. `"eur.usd"`).
    case malformed(String)
}

/// Production fetcher. Inject a custom `Fetcher` closure in tests to
/// stub URLSession round-trips without the URLProtocol-subclass dance.
public final class LiveCurrencyAPIClient: CurrencyAPIClient, @unchecked Sendable {

    public typealias Fetcher = @Sendable (URL) async throws -> (Data, HTTPURLResponse)

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Coffee",
        category: "CurrencyAPIClient"
    )

    private static let defaultTimeout: TimeInterval = 10

    // MARK: - Dependencies

    private let fetcher: Fetcher
    private let now: @Sendable () -> Date

    // MARK: - Init

    /// - Parameter fetcher: The HTTP transport. Defaults to a shared
    ///   `URLSession`-backed implementation. Tests inject a closure
    ///   that returns canned `(Data, HTTPURLResponse)` pairs.
    /// - Parameter now: Wall-clock provider, injectable for
    ///   deterministic `fetchedAt` stamps in tests.
    public init(
        fetcher: @escaping Fetcher = LiveCurrencyAPIClient.defaultFetcher,
        now: @Sendable @escaping () -> Date = Date.init
    ) {
        self.fetcher = fetcher
        self.now = now
    }

    // MARK: - CurrencyAPIClient

    public func fetchLatest(base: String = "EUR") async throws -> FXSnapshot {
        let candidates = [
            Self.primaryURL(base: base),
            Self.fallbackURL(base: base),
        ]

        var failures: [String] = []
        for url in candidates {
            do {
                return try await fetchAndParse(url: url, base: base)
            } catch let CurrencyAPIError.network(reason) {
                // Network-class — try fallback.
                Self.log.notice("currency-api network failure on \(url.absoluteString, privacy: .public): \(reason, privacy: .public)")
                failures.append("\(url.host ?? url.absoluteString): \(reason)")
                continue
            } catch {
                // Malformed-response or programmer error — same source
                // feeds both endpoints, fallback won't help. Surface
                // immediately so the cache layer can fall back to its
                // stale snapshot rather than retry.
                throw error
            }
        }

        throw CurrencyAPIError.network(
            "all currency-api endpoints failed: \(failures.joined(separator: "; "))"
        )
    }

    // MARK: - URLs

    static func primaryURL(base: String) -> URL {
        URL(string: "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/\(base.lowercased()).json")!
    }

    static func fallbackURL(base: String) -> URL {
        URL(string: "https://latest.currency-api.pages.dev/v1/currencies/\(base.lowercased()).json")!
    }

    // MARK: - Single-URL fetch

    private func fetchAndParse(url: URL, base: String) async throws -> FXSnapshot {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await fetcher(url)
        } catch {
            throw CurrencyAPIError.network("fetch failed: \(error.localizedDescription)")
        }

        guard (200..<300).contains(response.statusCode) else {
            throw CurrencyAPIError.network("non-2xx response: \(response.statusCode)")
        }

        return try CurrencyAPIResponseParser.parse(
            data: data,
            base: base,
            fetchedAt: now()
        )
    }

    // MARK: - Default fetcher

    /// Production-default `Fetcher`. Stored as a static let (rather
    /// than a method) so it can be referenced from the init's default
    /// argument expression without falling foul of Swift's
    /// "Covariant 'Self' / private symbol in default arg" rules.
    public static let defaultFetcher: Fetcher = { url in
        var request = URLRequest(url: url, timeoutInterval: defaultTimeout)
        request.httpMethod = "GET"
        request.setValue("coffee-ios/0.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CurrencyAPIError.network("non-HTTP response")
        }
        return (data, http)
    }
}

/// Pure parser exposed publicly for unit tests. Lives in this file
/// so the allowlist + parsing logic stay co-located with the client
/// that uses them.
public enum CurrencyAPIResponseParser {

    /// Parse a raw `currency-api` JSON body into an `FXSnapshot`.
    ///
    /// Behaviour:
    ///   - Reads the `date` field (ISO `YYYY-MM-DD`).
    ///   - Reads the rates sub-object at the lowercased `base` key.
    ///   - Drops the base self-reference (`eur.eur = 1`); iOS
    ///     `FXSnapshot.rate(for:)` short-circuits the base case.
    ///   - Filters to active ISO 4217 fiat per `ActiveFiatCurrencies.codes`
    ///     (drops crypto, precious metals, deprecated pre-EUR codes,
    ///     revalued duplicates, Crown-dependency variants).
    ///   - Uppercases all rate keys for lookup parity with iOS callers.
    ///   - Each rate is converted from `NSNumber` → string (shortest
    ///     decimal form) → `Decimal` to preserve up-to-8-decimal
    ///     upstream precision without the binary→decimal lossy step.
    ///
    /// - Throws: `CurrencyAPIError.malformed(_:)` with field-path
    ///   detail on shape violations.
    public static func parse(
        data: Data,
        base: String,
        fetchedAt: Date
    ) throws -> FXSnapshot {
        let raw: Any
        do {
            raw = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw CurrencyAPIError.malformed("invalid JSON: \(error.localizedDescription)")
        }

        guard let root = raw as? [String: Any] else {
            throw CurrencyAPIError.malformed("expected JSON object at root")
        }

        guard let dateString = root["date"] as? String else {
            throw CurrencyAPIError.malformed("date")
        }
        guard let date = FXSnapshotMapper.parseISODate(dateString) else {
            throw CurrencyAPIError.malformed("date(\(dateString))")
        }

        let baseLower = base.lowercased()
        guard let ratesRaw = root[baseLower] as? [String: Any] else {
            throw CurrencyAPIError.malformed(baseLower)
        }

        let baseUpper = base.uppercased()
        var rates: [String: Decimal] = [:]
        rates.reserveCapacity(ActiveFiatCurrencies.codes.count)

        for (code, value) in ratesRaw {
            let upper = code.uppercased()
            // Drop the base self-reference (always 1.0); iOS handles
            // base specially in FXSnapshot.rate(for:).
            if upper == baseUpper { continue }
            guard ActiveFiatCurrencies.codes.contains(upper) else { continue }

            guard let number = value as? NSNumber, !(value is Bool) else {
                throw CurrencyAPIError.malformed("\(baseLower).\(code): expected numeric rate")
            }
            guard let decimal = Self.decimal(from: number) else {
                throw CurrencyAPIError.malformed("\(baseLower).\(code): cannot convert \(number) to Decimal")
            }
            guard decimal > 0 else {
                throw CurrencyAPIError.malformed("\(baseLower).\(code): non-positive rate \(decimal)")
            }
            rates[upper] = decimal
        }

        guard !rates.isEmpty else {
            throw CurrencyAPIError.malformed("\(baseLower): no active ISO 4217 fiat rates in response")
        }

        return FXSnapshot(
            date: date,
            base: baseUpper,
            fetchedAt: fetchedAt,
            source: "currency-api",
            rates: rates
        )
    }

    /// Round-trip `NSNumber` → shortest-decimal-string → `Decimal`.
    ///
    /// The upstream feed publishes rates with up to 8 decimal places.
    /// The shortest-string form `(String(format: "%.10g", _:))`
    /// preserves Double precision faithfully for those magnitudes:
    /// e.g. `1.1639045` round-trips as `"1.1639045"` (not the messy
    /// `1.16390449999999990` you'd get from `Decimal(_:Double)`
    /// directly). Scientific notation (`"1.5e-05"`) is also supported
    /// by `Decimal(string:)` so very small rates parse correctly too.
    private static func decimal(from number: NSNumber) -> Decimal? {
        let str = String(format: "%.10g", number.doubleValue)
        return Decimal(string: str, locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// ISO 4217 active-fiat allowlist. Mirrors `ACTIVE_FIAT_CURRENCIES`
/// in `functions/src/fx/currencyApi.ts` byte-for-byte — keep both in
/// sync if you ever add a missing currency.
///
/// Curated to exclude:
///   - precious metals (XAU, XAG, XPT, XPD, XAUT)
///   - crypto (BTC, ETH, BNB, ADA, SOL, XRP, …)
///   - financial-only codes (XBA-XBD, XSU, XTS, XUA, XDR)
///   - deprecated pre-EUR currencies (ATS, BEF, DEM, FRF, GRD, IEP,
///     ITL, LUF, NLG, PTE, ESP, FIM, MTL, CYP, SIT, SKK, EEK, LTL, LVL)
///   - revalued currency duplicates (BYR superseded by BYN, MZM by MZN,
///     ROL by RON, TMM by TMT, VEB/VEF by VES/VED, AZM by AZN, GHC by
///     GHS, ZWD/ZWR by ZWG, SLL by SLE)
///   - Crown-dependency variants pegged 1:1 to GBP (GGP, IMP, JEP)
///   - HRK (Croatian kuna — replaced by EUR Jan 2023)
///
/// If a niche currency is missing here, add it to the set; the filter
/// is a denylist-of-noise rather than a strict whitelist of what users
/// may pick on the iOS picker (which uses `Locale.Currency.isoCurrencies`
/// and accepts anything ISO 4217). Missing rates fall back to "no
/// conversion available" on the client, which is the safe behaviour.
public enum ActiveFiatCurrencies {

    public static let codes: Set<String> = [
        "AED", "AFN", "ALL", "AMD", "ANG", "AOA", "ARS", "AUD", "AWG", "AZN",
        "BAM", "BBD", "BDT", "BGN", "BHD", "BIF", "BMD", "BND", "BOB", "BRL",
        "BSD", "BTN", "BWP", "BYN", "BZD",
        "CAD", "CDF", "CHF", "CLP", "CNH", "CNY", "COP", "CRC", "CUC", "CUP",
        "CVE", "CZK",
        "DJF", "DKK", "DOP", "DZD",
        "EGP", "ERN", "ETB", "EUR",
        "FJD", "FKP",
        "GBP", "GEL", "GHS", "GIP", "GMD", "GNF", "GTQ", "GYD",
        "HKD", "HNL", "HTG", "HUF",
        "IDR", "ILS", "INR", "IQD", "IRR", "ISK",
        "JMD", "JOD", "JPY",
        "KES", "KGS", "KHR", "KMF", "KPW", "KRW", "KWD", "KYD", "KZT",
        "LAK", "LBP", "LKR", "LRD", "LSL", "LYD",
        "MAD", "MDL", "MGA", "MKD", "MMK", "MNT", "MOP", "MRU", "MUR", "MVR",
        "MWK", "MXN", "MYR", "MZN",
        "NAD", "NGN", "NIO", "NOK", "NPR", "NZD",
        "OMR",
        "PAB", "PEN", "PGK", "PHP", "PKR", "PLN", "PYG",
        "QAR",
        "RON", "RSD", "RUB", "RWF",
        "SAR", "SBD", "SCR", "SDG", "SEK", "SGD", "SHP", "SLE", "SOS", "SRD",
        "SSP", "STN", "SYP", "SZL",
        "THB", "TJS", "TMT", "TND", "TOP", "TRY", "TTD", "TWD", "TZS",
        "UAH", "UGX", "USD", "UYU", "UZS",
        "VED", "VES", "VND", "VUV",
        "WST",
        "XAF", "XCD", "XCG", "XOF", "XPF",
        "YER",
        "ZAR", "ZMW", "ZWG",
    ]
}

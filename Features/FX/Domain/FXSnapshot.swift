import Foundation

/// One day's worth of exchange rates relative to a single base
/// currency. Populated by the `fxRefresh` Cloud Function (see
/// `functions/src/fx/refresh.ts`) and read on the client to convert
/// `Money` values between currencies for display and aggregation.
///
/// Why we keep rates in a single base
/// ----------------------------------
///
/// The upstream source (`@fawazahmed0/currency-api` via jsDelivr CDN,
/// C89 swap from Frankfurter — historic docs may carry the old
/// `"frankfurter.dev"` attribution, readers don't filter on it)
/// publishes one snapshot
/// per banking day with `EUR` as the base. We persist it 1:1 — same
/// base, same rate values — so:
///
/// 1. The Cloud Function is dumb and idempotent. No arithmetic on
///    rates (which would introduce rounding) before they hit
///    Firestore. Future audits can compare our doc to the upstream
///    feed byte-by-byte.
/// 2. Conversion math on the client is symmetric in both source and
///    target: `target = amount * (rate[target] / rate[source])`.
///    Works for any base, even bases that aren't represented in
///    the rate map (rate of base against itself is implicitly 1).
///
/// Why rates are `Decimal`, not `Double`
/// -------------------------------------
///
/// We use rates to scale `Money.amount`, which is also `Decimal` for
/// the precision reasons documented in `Money.swift`. Multiplying a
/// `Decimal` by a `Double` would force a lossy conversion, defeating
/// the purpose. Both the upstream feed and our own cache keep rates
/// as strings precisely so we can parse them back to `Decimal`
/// without going through a `Double`.
///
/// Date semantics
/// --------------
///
/// `date` is the **upstream** date — i.e. the date the rates apply
/// to per the ECB feed — not the moment the Cloud Function ran. On
/// weekends and holidays the same `date` is observed for several
/// days in a row; that's expected and the Cloud Function is wired
/// to upsert the same document under the same id, not duplicate.
public struct FXSnapshot: Equatable, Hashable, Sendable {

    /// The day these rates apply to, as published by the upstream
    /// source. Stored without a time component — only the calendar
    /// day matters. Encoded in Firestore as the ISO string `YYYY-MM-DD`
    /// (which doubles as the document id), and as `Date` here for
    /// type-safe comparison and formatting.
    public let date: Date

    /// ISO 4217 base currency, always uppercased ("EUR" for the
    /// currency-api feed). All entries in `rates` are expressed
    /// relative to this currency.
    public let base: String

    /// Wall-clock instant the Cloud Function fetched the data from
    /// upstream. Useful for telemetry and for the UI to disclose
    /// "rates updated 3 hours ago" without coupling to the daily
    /// publication time.
    public let fetchedAt: Date

    /// Upstream attribution, e.g. `"currency-api"` (post-C89) or
    /// `"frankfurter.dev"` for historic snapshots. Recorded so
    /// that if we ever migrate to a second source we can audit which
    /// historic snapshots came from which feed.
    public let source: String

    /// Map of ISO 4217 currency code → rate against `base`.
    ///
    /// The base currency itself is **not** present in this map: its
    /// rate against itself is implicitly 1. `rate(for:)` handles
    /// that case so callers don't have to.
    public let rates: [String: Decimal]

    public init(
        date: Date,
        base: String,
        fetchedAt: Date,
        source: String,
        rates: [String: Decimal]
    ) {
        self.date = date
        self.base = base.uppercased()
        self.fetchedAt = fetchedAt
        self.source = source
        // Defensive: uppercase keys on construction so callers can't
        // accidentally store "usd" and "USD" as separate entries.
        self.rates = Dictionary(uniqueKeysWithValues: rates.map { ($0.key.uppercased(), $0.value) })
    }
}

// MARK: - Lookup & conversion

extension FXSnapshot {

    /// Returns the rate for `currencyCode` against `base`, or `nil`
    /// when the currency isn't in this snapshot.
    ///
    /// The base currency's "rate against itself" of 1 is returned
    /// even when not explicitly present in `rates` — this is the
    /// natural mathematical identity, and making callers special-case
    /// it would be a footgun.
    public func rate(for currencyCode: String) -> Decimal? {
        let normalised = currencyCode.uppercased()
        if normalised == base { return 1 }
        return rates[normalised]
    }

    /// Converts `money` into `targetCurrency` using cross-rates derived
    /// from this snapshot's `base`.
    ///
    /// Returns `nil` when either side of the conversion is unknown
    /// — callers handle that explicitly rather than fall back to a
    /// silent zero, which would hide bugs.
    ///
    /// The target's currency code is uppercased on input so callers
    /// can pass `"usd"` without surprise. Money's own currency code
    /// is already uppercased by its initialiser.
    public func convert(_ money: Money, to targetCurrency: String) -> Money? {
        // Zero is zero in any currency: a free cup in a currency the
        // snapshot lacks must not land in the "no rate" bucket.
        if money.amount == 0 {
            return Money(amount: 0, currencyCode: targetCurrency)
        }
        guard let sourceRate = rate(for: money.currencyCode),
              let targetRate = rate(for: targetCurrency),
              sourceRate != 0 else {
            return nil
        }
        let converted = money.amount * targetRate / sourceRate
        return Money(amount: converted, currencyCode: targetCurrency)
    }
}

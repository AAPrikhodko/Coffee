import Foundation

/// Type-safe representation of a monetary amount in a specific currency.
///
/// Two design decisions worth calling out:
///
/// 1. `amount` is `Decimal`, never `Double`. Coffee prices come from
///    user input ("3.45") and are stored, summed, multiplied and shown
///    back to the user — `Double` accumulates rounding error in every
///    one of those steps. `Decimal` keeps the user's exact value.
///
/// 2. `currencyCode` is a plain `String` (the ISO 4217 code), not a
///    `CatalogCurrency` reference. This keeps `Money` decodable in
///    isolation: a record fetched from Firestore in a future app
///    version may carry a code the local catalog doesn't know about
///    yet, and we want that record to round-trip cleanly rather than
///    fail to decode. Lookups go through `currency` when needed.
public struct Money: Equatable, Hashable, Sendable, Codable {

    public let amount: Decimal
    /// ISO 4217 currency code, always uppercased ("USD", "RUB", ...).
    public let currencyCode: String

    public init(amount: Decimal, currencyCode: String) {
        self.amount = amount
        self.currencyCode = currencyCode.uppercased()
    }

    /// Zero-value money in the given currency. Useful as the neutral
    /// element of `Money.sum` and as a starting point for accumulators.
    public static func zero(in currencyCode: String) -> Money {
        Money(amount: 0, currencyCode: currencyCode)
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case amount
        case currencyCode
    }

    /// Custom decoder that runs the incoming `currencyCode` through the
    /// uppercasing init so legacy data with lowercase codes (e.g. early
    /// test records) round-trips into the canonical form.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let amount = try container.decode(Decimal.self, forKey: .amount)
        let rawCode = try container.decode(String.self, forKey: .currencyCode)
        self.init(amount: amount, currencyCode: rawCode)
    }
}

// MARK: - Catalog lookup

extension Money {
    /// Resolves the catalog entry for this money's currency, if known.
    /// Returns `nil` when iOS has no record of the code (extremely rare —
    /// only happens for hand-crafted invalid data).
    public var currency: CatalogCurrency? {
        CurrencyCatalog.find(currencyCode)
    }
}

// MARK: - Arithmetic

extension Money {
    /// Adds two `Money` values. Returns `nil` when the currencies don't
    /// match — the caller is expected to handle this explicitly rather
    /// than have the operation silently fail or trap.
    public func adding(_ other: Money) -> Money? {
        guard currencyCode == other.currencyCode else { return nil }
        return Money(amount: amount + other.amount, currencyCode: currencyCode)
    }

    public func subtracting(_ other: Money) -> Money? {
        guard currencyCode == other.currencyCode else { return nil }
        return Money(amount: amount - other.amount, currencyCode: currencyCode)
    }

    /// Multiplying money by a scalar (e.g. quantity, FX rate) is always
    /// safe and stays in the same currency. The FX layer in C24 uses
    /// this to convert amounts before recording them in display currency.
    public func multiplied(by multiplier: Decimal) -> Money {
        Money(amount: amount * multiplier, currencyCode: currencyCode)
    }

    public func negated() -> Money {
        Money(amount: -amount, currencyCode: currencyCode)
    }

    /// Sums a sequence of money values. Returns `nil` if the sequence is
    /// empty, or if any value uses a different currency from the first.
    /// Empty-vs-mixed is collapsed into one error case on purpose —
    /// callers that care about the difference can pre-check `isEmpty`.
    public static func sum<S: Sequence>(_ moneys: S) -> Money? where S.Element == Money {
        var iterator = moneys.makeIterator()
        guard let first = iterator.next() else { return nil }
        var total = first
        while let next = iterator.next() {
            guard let summed = total.adding(next) else { return nil }
            total = summed
        }
        return total
    }
}

// MARK: - Formatting

extension Money {
    /// Locale-aware currency string using iOS' built-in Decimal currency
    /// format. Example outputs:
    ///
    /// - en_US, USD → `$3.45`
    /// - ru_RU, USD → `3,45 $`
    /// - ru_RU, RUB → `3,45 ₽`
    ///
    /// - Parameter locale: Locale that controls decimal separators, group
    ///   separators and symbol placement. Defaults to `.current`.
    public func formatted(locale: Locale = .current) -> String {
        amount.formatted(.currency(code: currencyCode).locale(locale))
    }

    /// Price of a single record: "Free" for a zero amount (C108),
    /// otherwise `formatted(locale:)`.
    public func formattedPrice(locale: Locale = .current) -> String {
        amount == 0 ? String(localized: "record.price.free") : formatted(locale: locale)
    }

    /// Same as `formatted(locale:)` but with explicit fractional digits
    /// — used in places like the AddRecord summary where we always want
    /// two decimals regardless of currency conventions.
    public func formatted(locale: Locale = .current, fractionDigits: Int) -> String {
        let style = Decimal.FormatStyle.Currency(code: currencyCode, locale: locale)
            .precision(.fractionLength(fractionDigits))
        return amount.formatted(style)
    }
}

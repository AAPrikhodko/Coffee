import Foundation

/// Mutable form state behind the AddRecord screen.
///
/// Lives entirely in the Domain layer so it can be unit-tested without
/// pulling in SwiftUI. The View Model holds one of these and exposes
/// it via `@Observable`; the View binds individual fields with
/// `@Bindable`.
///
/// Two key design choices match how the rest of the app handles forms
/// (`UserProfileDraft` is the precedent):
///
/// 1. **String price input.** The amount the user types lives as
///    `priceAmountText` until validation. We *only* coerce to `Decimal`
///    in `parsedPriceAmount` / `build(...)`, so leading zeroes,
///    locale-specific separators and partially-typed values
///    (`"3,"`, `"."`) round-trip through the field without losing the
///    cursor or rejecting valid intermediate states.
///
/// 2. **`place` is `Location.Place?`.** C26 builds the form chrome
///    only — the map / search flow that produces a `Place` lands in
///    C27. The draft stores the field as optional from day one so the
///    submission path is identical once C27 wires it in: validation
///    just gates on `place != nil` plus the same field-level checks.
///
/// `placeTypeID` is part of `Location.Place`, but the picker for it is
/// rendered next to the map preview in the form. We keep it on the
/// draft alongside `place` so the user can pick it before / after
/// dropping the pin; `build(...)` re-stamps the place's `placeTypeID`
/// onto the final value so the two stay consistent.
public struct AddRecordDraft: Equatable, Sendable {

    // MARK: - Form fields

    public var drinkTypeID: String?
    public var drinkSizeID: String?

    /// Raw text the user has typed into the amount field. Parsed
    /// lazily by `parsedPriceAmount`. Keeping the string form
    /// preserves the user's intent (e.g. trailing decimal separator
    /// while typing) and avoids round-tripping through `Decimal`
    /// formatters on every keystroke.
    public var priceAmountText: String

    /// A free cup (C108) — a treat, a coffee at home, a work machine.
    /// Saved as a zero amount. `priceAmountText` is left alone while
    /// this is on, so switching it back off restores what was typed.
    public var isFree: Bool

    /// `true` when `isFree` was switched on by the "home" default
    /// rather than by the user, so leaving "home" can undo it.
    public var isFreeSetAutomatically: Bool

    /// ISO 4217 currency code. Defaults are seeded by the View Model
    /// from the user's profile.
    public var currencyCode: String

    /// When the coffee was consumed. Must be `≤ now` at submit time —
    /// the spec disallows logging future drinks.
    public var date: Date

    /// Date for a record started from a calendar day: that day at the
    /// current wall-clock time, never later than `now`. Starting from
    /// midnight made every such record read "00:00".
    public static func prefillDate(day: Date, now: Date, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: now)
        let combined = calendar.date(
            bySettingHour: time.hour ?? 0,
            minute: time.minute ?? 0,
            second: 0,
            of: day
        ) ?? calendar.startOfDay(for: day)
        return min(combined, now)
    }

    public var placeTypeID: String?

    /// Pin / address selected on the map. C26 always leaves this `nil`
    /// because the map flow lands in C27 — submit is gated on it
    /// being non-nil so the form cannot produce an invalid `Record`.
    public var place: Location.Place?

    /// Optional 1–5 rating. Not exposed in the C26 UI; reserved here
    /// so that C28+ can attach a rating control without re-shaping
    /// the draft.
    public var rating: Int?

    /// Optional free-text note. Same status as `rating` — reserved
    /// for a future UI surface.
    public var notes: String

    /// 2026-12-16: this record goes to the feed (for someone who
    /// shares). Off by default at "home", see `applyShareDefault`.
    public var sharesToFeed: Bool

    /// `true` when `sharesToFeed` was switched off by the "home"
    /// default, so leaving "home" can undo it.
    public var sharesToFeedSetAutomatically: Bool

    public init(
        drinkTypeID: String? = nil,
        drinkSizeID: String? = nil,
        priceAmountText: String = "",
        isFree: Bool = false,
        currencyCode: String = "",
        date: Date = .now,
        placeTypeID: String? = nil,
        place: Location.Place? = nil,
        rating: Int? = nil,
        notes: String = "",
        sharesToFeed: Bool = true
    ) {
        self.drinkTypeID = drinkTypeID
        self.drinkSizeID = drinkSizeID
        self.priceAmountText = priceAmountText
        self.isFree = isFree
        self.isFreeSetAutomatically = false
        self.currencyCode = currencyCode.uppercased()
        self.date = date
        self.placeTypeID = placeTypeID
        self.place = place
        self.rating = rating
        self.notes = notes
        self.sharesToFeed = sharesToFeed
        self.sharesToFeedSetAutomatically = false
    }
}

// MARK: - Validation

extension AddRecordDraft {

    public enum Field: Hashable, Sendable {
        case drinkType
        case drinkSize
        case priceAmount
        case currency
        case date
        case placeType
        case place
    }

    /// Maximum length of the optional note. Mirrors the loose limit
    /// described on `Record.notes` (1000 chars). Validation is at the
    /// draft layer so the UI can show a counter and the domain stays
    /// permissive on decode of legacy data.
    public static let maxNotesLength: Int = 1000

    /// Parses the typed amount into a `Decimal`, accepting both the
    /// user's locale separator (e.g. `","` in `ru_RU`) and the `"."`
    /// fallback so paste-from-clipboard always works. Returns `nil` if
    /// the string is empty, contains non-numeric junk, or overflows
    /// the `Decimal` parser.
    public var parsedPriceAmount: Decimal? {
        Self.parsePrice(priceAmountText)
    }

    /// Parses a user-typed price into a `Decimal`, tolerating both
    /// dot- and comma-decimal locales as well as common thousands
    /// separators.
    ///
    /// Strategy: normalise the string into the POSIX dotted form
    /// (`"1234.56"`) ourselves and then parse with `en_US_POSIX`,
    /// rather than relying on `Decimal(string:locale:)`. The latter
    /// is surprisingly lenient — `"3.45"` parses as `3` in a Russian
    /// locale because "." is treated as a group separator and the
    /// trailing "45" is discarded silently. Owning the normalisation
    /// gives us deterministic behaviour regardless of the user's
    /// device locale.
    ///
    /// Recognised inputs (all → `3.45`):
    /// - `"3.45"`, `"3,45"`
    /// - `"  3.45  "`, `"\u{00A0}3,45"`
    /// - `"1,234.56"` → `1234.56` (comma = thousands)
    /// - `"1.234,56"` → `1234.56` (dot   = thousands)
    /// - `"1 234,56"`, `"1\u{00A0}234.56"` → `1234.56`
    static func parsePrice(_ raw: String) -> Decimal? {
        var stripped = raw
        for whitespace in [" ", "\u{00A0}", "\t", "\n", "\r", "'", "_"] {
            stripped = stripped.replacingOccurrences(of: whitespace, with: "")
        }
        guard !stripped.isEmpty else { return nil }

        let lastDot = stripped.lastIndex(of: ".")
        let lastComma = stripped.lastIndex(of: ",")

        let decimalSeparator: Character?
        switch (lastDot, lastComma) {
        case (nil, nil):
            decimalSeparator = nil
        case (.some, nil):
            decimalSeparator = "."
        case (nil, .some):
            decimalSeparator = ","
        case (.some(let dot), .some(let comma)):
            // The rightmost separator wins; the other one is grouping.
            decimalSeparator = dot > comma ? "." : ","
        }

        let normalized: String
        if let decimalSeparator {
            normalized = stripped.reduce(into: "") { acc, ch in
                if ch == decimalSeparator {
                    acc.append(".")
                } else if ch != "." && ch != "," {
                    acc.append(ch)
                }
                // Other comma/dot occurrences are grouping — drop them.
            }
        } else {
            normalized = stripped
        }

        guard !normalized.isEmpty else { return nil }
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
              !value.isNaN else {
            return nil
        }
        return value
    }

    /// Set of fields whose value is missing or unacceptable. Empty
    /// means the draft can be submitted.
    ///
    /// - Parameters:
    ///   - now: Wall-clock upper bound. Records with a `date > now`
    ///     are rejected — see "no future records" rule.
    ///   - registeredAt: Optional lower bound. When supplied, records
    ///     dated before the user's registration are rejected. Defaults
    ///     to `nil` so legacy tests and callers without profile context
    ///     keep working; production wiring (HomeViewModel →
    ///     AddRecordViewModel) always passes `profile.createdAt`. The
    ///     pre-registration filter exists because Charts / Calendar
    ///     queries floor every period to `registeredAt`, and a
    ///     backdated record would silently disappear from those views.
    public func invalidFields(now: Date = .now, registeredAt: Date? = nil) -> Set<Field> {
        var invalid: Set<Field> = []

        if (drinkTypeID ?? "").isEmpty {
            invalid.insert(.drinkType)
        }
        if (drinkSizeID ?? "").isEmpty {
            invalid.insert(.drinkSize)
        }
        if (placeTypeID ?? "").isEmpty {
            invalid.insert(.placeType)
        }
        if currencyCode.count != 3 {
            invalid.insert(.currency)
        }

        if !isFree {
            if let amount = parsedPriceAmount {
                if amount <= 0 {
                    invalid.insert(.priceAmount)
                }
            } else {
                invalid.insert(.priceAmount)
            }
        }

        if date > now {
            invalid.insert(.date)
        }

        // C100a.2: day-level comparison against `registeredAt`.
        // Calendar tab normalises `selectedDay` to
        // `Calendar.startOfDay(for:)` (midnight, local), so a user
        // who registered earlier today and picks "today" in the
        // grid hands us `date = today 00:00:00`. Comparing that
        // raw timestamp against `registeredAt = today 09:00:00`
        // (their actual sign-up moment) flips `.date` invalid even
        // though both refer to the same calendar day.
        // Charts / Calendar period queries already floor everything
        // to startOfDay (see `CalendarMonthData` + `ChartsPeriod`),
        // so day-level alignment is the right semantic — "no
        // records dated on a day strictly before the day you
        // registered".
        if let registeredAt {
            let calendar = Calendar.current
            let dateDay = calendar.startOfDay(for: date)
            let registeredDay = calendar.startOfDay(for: registeredAt)
            if dateDay < registeredDay {
                invalid.insert(.date)
            }
        }

        if place == nil {
            invalid.insert(.place)
        }

        return invalid
    }

    public func isValid(now: Date = .now, registeredAt: Date? = nil) -> Bool {
        invalidFields(now: now, registeredAt: registeredAt).isEmpty
    }
}

// MARK: - Build

extension AddRecordDraft {
    /// Assembles a persistable `Record`, returning `nil` if the draft
    /// is incomplete. Callers should check `isValid(now:)` first;
    /// returning `nil` rather than throwing keeps the hot path
    /// allocation-free and matches `UserProfileDraft.build(...)`.
    ///
    /// - Parameters:
    ///   - userID: Owner of the record.
    ///   - now: Clock seam — used for `createdAt` / `updatedAt` and
    ///     to enforce the "no future records" rule. Defaults to
    ///     `Date.now`.
    ///   - registeredAt: Optional lower bound matching the validation
    ///     contract above; production callers pass `profile.createdAt`
    ///     so a draft that slipped through with `date < registeredAt`
    ///     fails to build instead of silently producing an orphaned
    ///     record.
    public func build(userID: String, now: Date = .now, registeredAt: Date? = nil) -> Record? {
        build(
            userID: userID,
            id: UUID(),
            createdAt: now,
            photoURLs: [],
            now: now,
            registeredAt: registeredAt
        )
    }

    /// Rebuilds an existing record from the edited draft (C101b).
    ///
    /// Identity, owner and creation stamp survive; everything the form
    /// can touch is taken from the draft. `photoURLs` is carried over
    /// unchanged because the submit path rewrites it after uploading
    /// whatever the user added — but carrying it means a caller who
    /// builds and saves without going through that path still gets a
    /// record with its photos attached rather than one that silently
    /// dropped them.
    public func build(
        updating existing: Record,
        now: Date = .now,
        registeredAt: Date? = nil
    ) -> Record? {
        build(
            userID: existing.userID,
            id: existing.id,
            createdAt: existing.createdAt,
            photoURLs: existing.photoURLs,
            now: now,
            registeredAt: registeredAt
        )
    }

    private func build(
        userID: String,
        id: UUID,
        createdAt: Date,
        photoURLs: [String],
        now: Date,
        registeredAt: Date?
    ) -> Record? {
        guard isValid(now: now, registeredAt: registeredAt) else { return nil }
        guard let drinkTypeID,
              let drinkSizeID,
              let placeTypeID,
              let amount = isFree ? 0 : parsedPriceAmount,
              let basePlace = place else {
            return nil
        }

        // Re-stamp `placeTypeID` onto the place so the form-level
        // picker is the single source of truth. The map flow may
        // hand us a place with an arbitrary placeTypeID; the user's
        // explicit pick wins.
        let stampedPlace = Location.Place(
            id: basePlace.id,
            name: basePlace.name,
            coordinates: basePlace.coordinates,
            address: basePlace.address,
            cityName: basePlace.cityName,
            countryCode: basePlace.countryCode,
            placeTypeID: placeTypeID,
            mapItemID: basePlace.mapItemID
        )

        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNotes: String? = trimmedNotes.isEmpty ? nil : String(trimmedNotes.prefix(Self.maxNotesLength))

        return Record(
            id: id,
            userID: userID,
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: Money(amount: amount, currencyCode: currencyCode),
            date: date,
            place: stampedPlace,
            rating: rating,
            notes: normalizedNotes,
            createdAt: createdAt,
            updatedAt: now,
            photoURLs: photoURLs,
            sharesToFeed: sharesToFeed
        )
    }
}

// MARK: - Free default (C108)

extension AddRecordDraft {

    /// Bundled place type that defaults the price to free.
    public static let homePlaceTypeID = "home"

    /// Coffee at home is usually free: picking "home" switches `isFree`
    /// on, and leaving "home" switches it back off — but only while the
    /// user hasn't expressed a price themselves (typed digits, flipped
    /// the toggle, or is editing a saved record).
    public mutating func applyFreeDefault(userChosePrice: Bool) {
        guard !userChosePrice else { return }
        if placeTypeID == Self.homePlaceTypeID {
            guard !isFree else { return }
            isFree = true
            isFreeSetAutomatically = true
        } else if isFree, isFreeSetAutomatically {
            isFree = false
            isFreeSetAutomatically = false
        }
    }
}

// MARK: - Feed default (2026-12-16)

extension AddRecordDraft {

    /// Coffee at home stays out of the feed unless asked: picking
    /// "home" switches sharing off, leaving "home" switches it back
    /// on — only while the user hasn't chosen themselves (or is
    /// editing a saved record).
    public mutating func applyShareDefault(userChoseSharing: Bool) {
        guard !userChoseSharing else { return }
        if placeTypeID == Self.homePlaceTypeID {
            guard sharesToFeed else { return }
            sharesToFeed = false
            sharesToFeedSetAutomatically = true
        } else if !sharesToFeed, sharesToFeedSetAutomatically {
            sharesToFeed = true
            sharesToFeedSetAutomatically = false
        }
    }
}

// MARK: - Seeding from an existing record

extension AddRecordDraft {

    /// Fills a draft from a record the user is about to edit (C101b).
    ///
    /// The one field that needs care is the price. `priceAmountText`
    /// holds what the numpad emitted, which is always POSIX-dotted and
    /// ungrouped regardless of locale (see
    /// `AddRecordNumpadEngine.canonicalSeparator`), so the seed has to
    /// be written the same way — handing the numpad a locale-formatted
    /// `"1 234,50"` would leave the user backspacing through separators
    /// they never typed.
    public init(editing record: Record) {
        self.init(
            drinkTypeID: record.drinkTypeID,
            drinkSizeID: record.drinkSizeID,
            priceAmountText: record.price.amount == 0 ? "" : Self.priceText(record.price),
            isFree: record.price.amount == 0,
            currencyCode: record.price.currencyCode,
            date: record.date,
            placeTypeID: record.place.placeTypeID,
            place: record.place,
            rating: record.rating,
            notes: record.notes ?? "",
            sharesToFeed: record.sharesToFeed
        )
    }

    /// Renders an amount in the numpad's own notation: a dot
    /// separator and no grouping.
    ///
    /// Fraction digits follow the currency exactly — padded, so a
    /// price reads as a price (`4.20`, not `4.2`), and capped, so a
    /// JPY record does not open as `250.00`.
    static func priceText(_ money: Money) -> String {
        let digits = AddRecordNumpadEngine.fractionDigits(
            forCurrencyCode: money.currencyCode
        )
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = digits
        formatter.maximumFractionDigits = digits
        formatter.roundingMode = .halfUp
        let number = NSDecimalNumber(decimal: money.amount)
        return formatter.string(from: number) ?? "\(money.amount)"
    }
}

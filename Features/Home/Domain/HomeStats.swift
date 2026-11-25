import Foundation

/// Aggregate metrics rendered by the Home screen.
///
/// Computed once per records-observation tick — see
/// `HomeViewModel.recompute(records:snapshot:)`. The struct is value-type
/// + `Equatable` so the view animates the hero only when the numbers
/// genuinely change.
///
/// Two metric families
/// -------------------
///
/// **Lifetime** (`cupsCount`, `totalSpent`, `unconvertedRecordsCount`)
/// — sums over every record the user has ever logged. These power the
/// main stats card.
///
/// **Trends** (`cupsLast10Days`, `cupsLast10DaysChangePercent`,
/// `cupsLast10DaysSeries`, `spentLast365Days`) — period-scoped
/// metrics that give the dashboard a sense of motion lifetime totals
/// can't.
///
/// The 10-day metric is **calendar-day** based: exactly the 10 most
/// recent calendar days including the day of `now` (so 9 previous
/// days + today). This keeps `cupsLast10Days == series.reduce(0, +)`
/// always true, which would not hold under a "last 10×24 h" window
/// across a noon-anchored `now`. The 365-day window stays time-based
/// because the sparkline doesn't go that far back, and a 365-day
/// boundary at noon is indistinguishable from a calendar-day one
/// for users.
///
/// Why "best-effort" totals
/// -----------------------
///
/// Records carry their **original** purchase currency (a coffee bought
/// in Tokyo stays in JPY forever — see `Record.price` doc). Summing
/// across currencies requires an FX snapshot. If a record's currency
/// is missing from the snapshot — or the snapshot itself failed to
/// load — we still want the screen to render *something* useful, so:
///
/// - `cupsCount` is always exact.
/// - `totalSpent` covers only records that converted cleanly.
/// - `unconvertedRecordsCount` lets the UI disclose "X of N converted"
///   instead of silently lying about the total.
///
/// `spentLast365Days` follows the same convertibility rule as
/// `totalSpent`; the lifetime disclosure is reused rather than
/// duplicating per-period banners. Period filtering happens **before**
/// the same conversion pass, so unconverted records inside the
/// period are absorbed into `unconvertedRecordsCount` exactly the
/// same way lifetime ones are — there's no double-counting.
public struct HomeStats: Equatable, Sendable {

    // MARK: - Lifetime

    /// Total number of records the user has logged. Never lossy —
    /// counted independently of FX availability.
    public let cupsCount: Int

    /// Sum of every convertible record's price, expressed in the
    /// user's base currency. Zero when the user has no records or no
    /// snapshot was provided.
    public let totalSpent: Money

    /// Count of records that couldn't be converted (currency missing
    /// from the snapshot, or no snapshot at all). Surfaces a small
    /// note in the hero so users aren't surprised by a low total.
    public let unconvertedRecordsCount: Int

    // MARK: - Trends

    /// Records within the 10 most recent calendar days (the day of
    /// `now` plus the 9 days before it). Always exact — independent
    /// of FX availability. Equals `cupsLast10DaysSeries.reduce(0, +)`.
    public let cupsLast10Days: Int

    /// Percent change of `cupsLast10Days` versus the immediately
    /// preceding 10-day window (days 11–20 ago). `nil` when the
    /// previous window had zero records — there's no meaningful
    /// baseline to divide by, so the UI shows a "new" indicator
    /// instead of "+∞%".
    public let cupsLast10DaysChangePercent: Double?

    /// Per-day cup counts for the 10-day window, **oldest first**.
    /// `series[0]` is the day of `now − 9 days`, `series[9]` is the
    /// day of `now`. Length is always 10; days with no records have
    /// a count of zero. Drives the sparkline next to
    /// `cupsLast10Days`.
    public let cupsLast10DaysSeries: [Int]

    /// Sum of every convertible record's price *over the rolling
    /// 365-day window ending at `now`*, expressed in the user's base
    /// currency. Anchored via `calendar.date(byAdding: .day, value:
    /// -365, to: now)` so DST shifts don't bleed an extra day in or
    /// out. Same convertibility semantics as `totalSpent`.
    public let spentLast365Days: Money

    public init(
        cupsCount: Int,
        totalSpent: Money,
        unconvertedRecordsCount: Int,
        cupsLast10Days: Int,
        cupsLast10DaysChangePercent: Double?,
        cupsLast10DaysSeries: [Int],
        spentLast365Days: Money
    ) {
        self.cupsCount = cupsCount
        self.totalSpent = totalSpent
        self.unconvertedRecordsCount = unconvertedRecordsCount
        self.cupsLast10Days = cupsLast10Days
        self.cupsLast10DaysChangePercent = cupsLast10DaysChangePercent
        self.cupsLast10DaysSeries = cupsLast10DaysSeries
        self.spentLast365Days = spentLast365Days
    }

    /// Empty-state value used before the first observation tick lands
    /// and as the seed for tests. The currency code is a placeholder —
    /// `HomeViewModel` always rebuilds the value with the user's base
    /// currency the moment it has data.
    public static let empty = HomeStats(
        cupsCount: 0,
        totalSpent: Money.zero(in: "USD"),
        unconvertedRecordsCount: 0,
        cupsLast10Days: 0,
        cupsLast10DaysChangePercent: nil,
        cupsLast10DaysSeries: Array(repeating: 0, count: 10),
        spentLast365Days: Money.zero(in: "USD")
    )

    /// Pure aggregator. Lives here (not on the view model) so unit
    /// tests can pin currency and date-window edge cases without
    /// spinning up an `@Observable`.
    ///
    /// - Parameters:
    ///   - records: All records the user owns.
    ///   - baseCurrencyCode: ISO 4217 code the totals must end up in.
    ///   - snapshot: Optional FX snapshot. When `nil`, only same-base
    ///     records contribute to monetary totals.
    ///   - now: "Wall-clock now" used for period boundaries.
    ///     Required (no default) so call-sites don't accidentally
    ///     bake `Date()` into a recompute and break determinism.
    ///   - calendar: Calendar used to anchor the 10-day and 365-day
    ///     rolling windows. Defaults to `.current`; tests pin it to a
    ///     Gregorian/UTC pair for repeatability.
    /// True when a lifetime total includes a non-free record paid in
    /// another currency, i.e. the total depends on today's FX rate and
    /// should say so (C113).
    public static func includesConvertedSpend(
        records: [Record],
        baseCurrencyCode: String
    ) -> Bool {
        let base = baseCurrencyCode.uppercased()
        return records.contains {
            $0.price.amount != 0 && $0.price.currencyCode.uppercased() != base
        }
    }

    public static func compute(
        records: [Record],
        baseCurrencyCode: String,
        snapshot: FXSnapshot?,
        now: Date,
        calendar: Calendar = .current
    ) -> HomeStats {
        let base = baseCurrencyCode.uppercased()
        // Calendar-day anchors for the 10-day metric. `today` is the
        // start of the calendar day that contains `now`; the current
        // 10-day window is days [today−9 … today], the previous one
        // is days [today−19 … today−10].
        let today = calendar.startOfDay(for: now)
        // `addingTimeInterval` fallback keeps the function total even
        // if `Calendar.date(byAdding:)` somehow returns nil — in that
        // case the 10-day stats degrade to zeros rather than crash.
        let yearAgo = calendar.date(byAdding: .day, value: -365, to: now)
            ?? now.addingTimeInterval(-365 * 86_400)

        var series = Array(repeating: 0, count: 10)
        var cupsCurrent10 = 0
        var cupsPrevious10 = 0

        var total: Decimal = 0
        var unconverted = 0
        var rolling365Total: Decimal = 0

        for record in records {
            // Period membership is independent of FX — count first,
            // convert second, so the cup count never depends on
            // whether a snapshot was loaded.
            let recordDay = calendar.startOfDay(for: record.date)
            if let daysFromToday = calendar.dateComponents([.day], from: recordDay, to: today).day {
                if daysFromToday >= 0 && daysFromToday <= 9 {
                    series[9 - daysFromToday] += 1
                    cupsCurrent10 += 1
                } else if daysFromToday >= 10 && daysFromToday <= 19 {
                    cupsPrevious10 += 1
                }
                // daysFromToday < 0 (future) or > 19 (older) — ignore
                // for the 10-day metrics. Future-dated records can
                // briefly appear while the user is editing; the
                // sparkline must not include them.
            }

            let inLast365 = record.date >= yearAgo && record.date <= now

            // Conversion pass: identical logic for lifetime and
            // rolling-365 totals, so a record converts (or doesn't)
            // the same way for both.
            let convertedAmount: Decimal? = {
                if record.price.currencyCode == base {
                    return record.price.amount
                }
                if let snapshot,
                   let converted = snapshot.convert(record.price, to: base) {
                    return converted.amount
                }
                return nil
            }()

            if let amount = convertedAmount {
                total += amount
                if inLast365 { rolling365Total += amount }
            } else {
                unconverted += 1
            }
        }

        // Percent change vs the prior 10-day window. `nil` when there
        // is no baseline (previous window empty) — the UI surfaces a
        // "first time" pill instead of "+∞%". When both windows are
        // empty we still return `nil` because there's nothing to
        // compare; the pill stays hidden.
        let changePct: Double? = {
            guard cupsPrevious10 > 0 else { return nil }
            let delta = Double(cupsCurrent10 - cupsPrevious10)
            return delta / Double(cupsPrevious10) * 100
        }()

        return HomeStats(
            cupsCount: records.count,
            totalSpent: Money(amount: total, currencyCode: base),
            unconvertedRecordsCount: unconverted,
            cupsLast10Days: cupsCurrent10,
            cupsLast10DaysChangePercent: changePct,
            cupsLast10DaysSeries: series,
            spentLast365Days: Money(amount: rolling365Total, currencyCode: base)
        )
    }
}

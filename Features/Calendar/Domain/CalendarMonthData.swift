import Foundation

/// Per-day visual data for a single month in the Calendar tab (C52).
///
/// `UICalendarView` (C54) asks its `dataSource` for one decoration per
/// rendered day. Building those decorations from raw `[Record]` on
/// every `decorationFor:` callback is wasteful — the per-month
/// aggregation we need is the same regardless of which day the
/// delegate is currently asking about. `CalendarMonthData.compute(...)`
/// front-loads that work into a `[Date: CalendarDayData]` lookup,
/// keyed by `calendar.startOfDay(for: record.date)`, so the
/// presentation layer just does an O(1) dictionary read per cell.
///
/// Why pure core
/// -------------
///
/// Aggregation has interesting boundary behaviour — DST, calendar
/// `firstWeekday`, the "no records before `registeredAt`" invariant
/// from C43-polish, the "no records in the future" guard against
/// dirty live data — and we want to test all of it without booting
/// `UICalendarView`. Keeping `compute(...)` static and free of any
/// SwiftUI/UIKit imports means the C52 test suite hits this in pure
/// XCTest, while C54 (the bridge) just calls it and trusts the
/// shape.
///
/// Why not the dominant **color index**
/// ------------------------------------
///
/// We could pre-resolve the dominant drink type to a palette index
/// here. We don't — the resolution depends on whether the type is
/// system (mapped via `ChartsItemPalette` head colours by catalog
/// position) or custom (uses the user's per-type `colorHex` /
/// emoji). That's presentation knowledge — pure-core stays out of
/// it. We hand back the raw `dominantDrinkTypeID: String?`; the
/// C54 bridge does the colour mapping next to where the cell is
/// painted.
public struct CalendarDayData: Equatable, Sendable {

    /// Total records logged on this calendar day, before any
    /// dot-cap. Drives a11y labels ("3 records on May 8") and the
    /// records-list section under the grid (C55).
    public let recordCount: Int

    /// How many dots to render under the day cell. Clamped to
    /// `CalendarMonthData.maxDots` (3) so 5 cups doesn't paint a
    /// dense visual block. Apple Calendar.app uses the same
    /// 3-dot ceiling for events.
    public let dotCount: Int

    /// True when `recordCount > maxDots` — renderer appends a
    /// tiny "+" after the dot row. Surfacing it as a flag (rather
    /// than baking it into a string here) keeps the presentation
    /// free to choose how to show "+" (Image / Text / nothing).
    public let hasOverflow: Bool

    /// Drink type id of the day's dominant cup (most-frequent),
    /// for the dot colour. `nil` only when `recordCount == 0`,
    /// in which case the renderer skips the day entirely.
    ///
    /// **Tie-break:** alphabetic ascending on the id. Determinism
    /// matters because `daysData` is consumed by SwiftUI body
    /// re-renders — same input must produce the same dot colour
    /// twice in a row, otherwise the colour flickers between
    /// equal-frequency types on every refresh.
    public let dominantDrinkTypeID: String?

    public init(
        recordCount: Int,
        dotCount: Int,
        hasOverflow: Bool,
        dominantDrinkTypeID: String?
    ) {
        self.recordCount = recordCount
        self.dotCount = dotCount
        self.hasOverflow = hasOverflow
        self.dominantDrinkTypeID = dominantDrinkTypeID
    }
}

public enum CalendarMonthData {

    /// Visual ceiling on dots per cell. 3 keeps the row readable
    /// at the small day-cell footprint inside `UICalendarView`,
    /// matches Apple Calendar.app's event dot cap, and makes the
    /// "+" overflow indicator meaningful (it kicks in for the
    /// 4-cups-and-up days, which is the user segment for whom
    /// "lots" is the message).
    public static let maxDots: Int = 3

    /// Builds the per-day lookup for `displayedMonth`.
    ///
    /// Filtering rules — what makes it into the dictionary:
    ///
    /// 1. The record's wall-clock `date` must fall within
    ///    `displayedMonth`'s `dateInterval(of: .month)` boundary
    ///    in the supplied calendar.
    /// 2. The record's date must not predate `registeredAt`. New
    ///    records can never violate this (C43-polish enforces it
    ///    in `AddRecord`), but legacy / dev-account records may —
    ///    we belt-and-braces it here so a dirty repo doesn't
    ///    paint dots on disabled cells.
    /// 3. The record's date must not be in the future relative to
    ///    `now`. Same defensive intent — `observeAll()` can
    ///    surface anything; we don't trust it blindly.
    ///
    /// Days with **zero qualifying records are absent** from the
    /// dictionary. The renderer handles missing keys as
    /// "decorate nothing" — sparser dictionary, faster lookups.
    ///
    /// **Cost:** O(N) over `records` where N is "records ever
    /// loaded for the user" (≤ a few thousand realistically),
    /// plus an O(K) per-day grouping where K ≤ 31. Cheap; called
    /// once per month change, not once per cell.
    public static func compute(
        records: [Record],
        displayedMonth: Date,
        registeredAt: Date,
        now: Date,
        calendar: Calendar
    ) -> [Date: CalendarDayData] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: displayedMonth) else {
            // Pathological calendar (corrupt time zone, e.g.). We
            // could throw, but the caller is a SwiftUI view and
            // would just render an empty grid anyway — same outcome.
            return [:]
        }

        let registeredDayStart = calendar.startOfDay(for: registeredAt)
        let monthFiltered = records.lazy.filter { record in
            // We want a half-open `[start, end)` membership: end-of-
            // month 23:59:59 inside, midnight of the next month
            // (== monthInterval.end) outside. `DateInterval.contains`
            // is **closed** in Apple's implementation (it includes
            // `end`) — that would put May 1 00:00 into April. So we
            // do the comparison ourselves.
            guard
                record.date >= monthInterval.start,
                record.date < monthInterval.end
            else { return false }
            // Ignore "back-dated before sign-up" data — defensive,
            // see filtering rule 2 above.
            if record.date < registeredDayStart { return false }
            // Ignore future-dated records — defensive, rule 3.
            if record.date > now { return false }
            return true
        }

        // Bucket by start-of-day in the supplied calendar. We use
        // `Calendar.startOfDay`, not date arithmetic with 86 400
        // seconds, so DST transitions don't drop or duplicate a
        // day.
        var grouped: [Date: [Record]] = [:]
        for record in monthFiltered {
            let dayKey = calendar.startOfDay(for: record.date)
            grouped[dayKey, default: []].append(record)
        }

        var result: [Date: CalendarDayData] = [:]
        result.reserveCapacity(grouped.count)
        for (dayKey, dayRecords) in grouped {
            let count = dayRecords.count
            result[dayKey] = CalendarDayData(
                recordCount: count,
                dotCount: min(count, maxDots),
                hasOverflow: count > maxDots,
                dominantDrinkTypeID: dominantDrinkTypeID(in: dayRecords)
            )
        }
        return result
    }

    /// Most-frequent `drinkTypeID` in `dayRecords`. Ties broken
    /// alphabetically ascending so the dot colour is stable
    /// across re-renders.
    ///
    /// Pre: `dayRecords.isEmpty == false` (we only call this from
    /// inside the loop where the day already has at least one
    /// record). Even so, returns `nil` defensively rather than
    /// trapping — this code lives in the hot path of every month
    /// change.
    static func dominantDrinkTypeID(in dayRecords: [Record]) -> String? {
        guard !dayRecords.isEmpty else { return nil }
        var counts: [String: Int] = [:]
        for record in dayRecords {
            counts[record.drinkTypeID, default: 0] += 1
        }
        // Sort: by count desc, then by id asc for tie-break. We
        // need stable ordering — Dictionary iteration in Swift is
        // unspecified, so the sort is what gives us determinism.
        let winner = counts.max { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            return lhs.key > rhs.key   // reverse for "asc wins ties"
        }
        return winner?.key
    }
}

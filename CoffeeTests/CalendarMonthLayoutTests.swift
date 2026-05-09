import XCTest
@testable import Coffee

/// Pure-core tests for `CalendarMonthLayout` (C55 polish v3 + v5.3).
///
/// `CalendarMonthGrid` reads `gridDays(for:calendar:)` once per body
/// to lay out 28 / 35 / 42 cells (4 / 5 / 6 rows respectively).
/// Getting the leading-blanks count off by one shifts the entire
/// month visually. These tests pin the boundary behaviour we care
/// about most:
///
/// - Slot count is always a multiple of 7, in `[28, 42]` (polish v5.3
///   moved from a pinned 42 to dynamic row count to kill an empty
///   trailing row floating below short months).
/// - First non-nil slot equals start-of-month.
/// - Leading blank count matches `(weekdayOf1st - firstWeekday + 7) % 7`
///   for both Sunday-first and Monday-first calendars.
/// - Trailing whole-week-of-`nil`s are trimmed; partially-filled
///   rows keep their inner blanks.
/// - `orderedWeekdaySymbols` rotates correctly to `firstWeekday`.
final class CalendarMonthLayoutTests: XCTestCase {

    // MARK: - Fixtures

    private func gregorian(firstWeekday: Int) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        c.locale = Locale(identifier: "en_US_POSIX")
        c.firstWeekday = firstWeekday
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar) -> Date {
        let components = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: year, month: month, day: day, hour: 12
        )
        return components.date!
    }

    // MARK: - gridDays

    /// Across every month of 2026, the slot count must:
    /// (a) be a multiple of 7 (whole rows only),
    /// (b) sit in `[28, 42]` (between 4 and 6 rows).
    /// Polish v5.3 invariant.
    func test_gridDays_returnsMultipleOfSeven_inRange28To42() {
        for firstWeekday in [1, 2] {                            // Sun- and Mon-first calendars
            let calendar = gregorian(firstWeekday: firstWeekday)
            for month in 1...12 {
                let slots = CalendarMonthLayout.gridDays(
                    for: date(2026, month, 15, in: calendar),
                    calendar: calendar
                )
                XCTAssertEqual(
                    slots.count % 7, 0,
                    "month \(month) firstWeekday \(firstWeekday): count \(slots.count) must be a multiple of 7"
                )
                XCTAssertGreaterThanOrEqual(slots.count, 28, "month \(month) firstWeekday \(firstWeekday): minimum 4 rows")
                XCTAssertLessThanOrEqual(slots.count, 42, "month \(month) firstWeekday \(firstWeekday): maximum 6 rows")
            }
        }
    }

    /// April 2026 with Mon-first calendar fits exactly in 5 rows
    /// (3 blanks + 30 days + 2 blanks = 35 slots). This was the
    /// "огромный промежуток" case in the polish v5.3 smoke screenshot:
    /// the old fixed-42 layout floated an empty 6th row beneath it.
    func test_gridDays_april2026_mondayFirst_returnsFiveRows() {
        let calendar = gregorian(firstWeekday: 2)
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 4, 1, in: calendar), calendar: calendar)
        XCTAssertEqual(slots.count, 35, "April 2026 Mon-first should occupy 5 rows")
    }

    /// August 2026 with Mon-first calendar starts on a Saturday:
    /// 5 leading blanks + 31 days = 36 cells, padded to 42 (1 row of
    /// trailing blanks survives the trim because the suffix-7 mix
    /// includes Aug 31, so trim stops there).
    func test_gridDays_august2026_mondayFirst_returnsSixRows() {
        let calendar = gregorian(firstWeekday: 2)
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 8, 1, in: calendar), calendar: calendar)
        XCTAssertEqual(slots.count, 42, "August 2026 Mon-first should need 6 rows")
    }

    /// May 2026 starts on a Friday. With Sunday-first calendar (US),
    /// 5 leading blanks (Sun-Mon-Tue-Wed-Thu).
    func test_gridDays_sundayFirst_may2026_hasFiveLeadingBlanks() {
        let calendar = gregorian(firstWeekday: 1)
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 5, 1, in: calendar), calendar: calendar)
        for i in 0..<5 {
            XCTAssertNil(slots[i], "slot \(i) should be a leading blank")
        }
        XCTAssertNotNil(slots[5], "slot 5 should be May 1")
    }

    /// May 2026 starts on a Friday. With Monday-first calendar (RU),
    /// 4 leading blanks (Mon-Tue-Wed-Thu).
    func test_gridDays_mondayFirst_may2026_hasFourLeadingBlanks() {
        let calendar = gregorian(firstWeekday: 2)
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 5, 1, in: calendar), calendar: calendar)
        for i in 0..<4 {
            XCTAssertNil(slots[i], "slot \(i) should be a leading blank")
        }
        XCTAssertNotNil(slots[4], "slot 4 should be May 1")
    }

    func test_gridDays_firstNonNilSlot_equalsStartOfMonth() {
        let calendar = gregorian(firstWeekday: 2)
        let month = date(2026, 5, 15, in: calendar)
        let slots = CalendarMonthLayout.gridDays(for: month, calendar: calendar)
        let firstDate = slots.compactMap { $0 }.first
        let expected = calendar.dateInterval(of: .month, for: month)?.start
        XCTAssertEqual(firstDate, expected)
    }

    func test_gridDays_includesAllDaysOfMonth() {
        let calendar = gregorian(firstWeekday: 2)
        // May 2026 = 31 days.
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 5, 15, in: calendar), calendar: calendar)
        let nonNil = slots.compactMap { $0 }
        XCTAssertEqual(nonNil.count, 31)
        let days = nonNil.map { calendar.component(.day, from: $0) }
        XCTAssertEqual(days, Array(1...31))
    }

    /// February 2026 = 28 days, starts on Sunday. With Sunday-first
    /// calendar 28 days fit on **exactly** 4 rows (4×7=28) — no
    /// leading blanks, no trailing blanks. Polish v5.3 trims the two
    /// previously-empty trailing rows (slots 28..41) entirely; the
    /// returned array is exactly 28 dates, all non-nil.
    func test_gridDays_feb2026_sundayFirst_returnsExactlyFourRows() {
        let calendar = gregorian(firstWeekday: 1)
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 2, 1, in: calendar), calendar: calendar)
        XCTAssertEqual(slots.count, 28, "Feb 2026 Sun-first packs exactly into 4 rows")
        XCTAssertNotNil(slots[0])
        XCTAssertEqual(calendar.component(.day, from: slots[0]!), 1)
        for (i, slot) in slots.enumerated() {
            XCTAssertNotNil(slot, "slot \(i) should be a concrete date — no blanks in this layout")
        }
    }

    /// March 2026 — DST transition (Europe/Moscow stays UTC+3
    /// year-round, so no transition there). Use America/New_York to
    /// exercise spring-forward; March 8 jumps from 02:00 → 03:00.
    /// We just want `gridDays` to produce 31 entries, no drops.
    func test_gridDays_dstSpringForward_doesNotDropOrDuplicateDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 1
        let slots = CalendarMonthLayout.gridDays(
            for: date(2026, 3, 15, in: calendar),
            calendar: calendar
        )
        let nonNil = slots.compactMap { $0 }
        XCTAssertEqual(nonNil.count, 31)
        let days = nonNil.map { calendar.component(.day, from: $0) }
        XCTAssertEqual(days, Array(1...31))
    }

    /// All non-nil slots must be normalised to start-of-day in the
    /// supplied calendar — the cell uses them as `daysData` keys.
    func test_gridDays_nonNilSlots_areStartOfDay() {
        let calendar = gregorian(firstWeekday: 2)
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 5, 15, in: calendar), calendar: calendar)
        for case let day? in slots {
            let components = calendar.dateComponents([.hour, .minute, .second], from: day)
            XCTAssertEqual(components.hour, 0)
            XCTAssertEqual(components.minute, 0)
            XCTAssertEqual(components.second, 0)
        }
    }

    // MARK: - orderedWeekdaySymbols

    func test_orderedWeekdaySymbols_sundayFirst_startsWithSunday() {
        let calendar = gregorian(firstWeekday: 1)
        let symbols = CalendarMonthLayout.orderedWeekdaySymbols(calendar: calendar)
        XCTAssertEqual(symbols.count, 7)
        // First symbol corresponds to Sunday in en_US_POSIX → "S".
        XCTAssertEqual(symbols.first, calendar.veryShortStandaloneWeekdaySymbols[0])
    }

    func test_orderedWeekdaySymbols_mondayFirst_startsWithMonday() {
        let calendar = gregorian(firstWeekday: 2)
        let symbols = CalendarMonthLayout.orderedWeekdaySymbols(calendar: calendar)
        XCTAssertEqual(symbols.count, 7)
        // First symbol corresponds to Monday → calendar's index 1 in
        // veryShortStandaloneWeekdaySymbols.
        XCTAssertEqual(symbols.first, calendar.veryShortStandaloneWeekdaySymbols[1])
    }

    /// Symbols can repeat across weekdays (en_US's "S" is both Sun
    /// and Sat), so we can't just put them in a `Set` and check the
    /// count. Instead we verify both rotations contain the same
    /// **multiset** of symbols and that swapping back to canonical
    /// order recovers the calendar's underlying symbol array.
    func test_orderedWeekdaySymbols_preservesAllSevenSymbols() {
        let sundayFirst = gregorian(firstWeekday: 1)
        let mondayFirst = gregorian(firstWeekday: 2)
        let s1 = CalendarMonthLayout.orderedWeekdaySymbols(calendar: sundayFirst).sorted()
        let s2 = CalendarMonthLayout.orderedWeekdaySymbols(calendar: mondayFirst).sorted()
        XCTAssertEqual(s1.count, 7)
        XCTAssertEqual(s1, s2)
        XCTAssertEqual(s1, sundayFirst.veryShortStandaloneWeekdaySymbols.sorted())
    }

    // MARK: - monthsBetween

    func test_monthsBetween_returnsPositiveForward() {
        let calendar = gregorian(firstWeekday: 2)
        let a = date(2026, 1, 1, in: calendar)
        let b = date(2026, 5, 1, in: calendar)
        XCTAssertEqual(CalendarMonthLayout.monthsBetween(a, b, calendar: calendar), 4)
    }

    func test_monthsBetween_returnsNegativeBackward() {
        let calendar = gregorian(firstWeekday: 2)
        let a = date(2026, 5, 1, in: calendar)
        let b = date(2026, 1, 1, in: calendar)
        XCTAssertEqual(CalendarMonthLayout.monthsBetween(a, b, calendar: calendar), -4)
    }
}

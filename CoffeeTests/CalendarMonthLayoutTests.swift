import XCTest
@testable import Coffee

/// Pure-core tests for `CalendarMonthLayout` (C55 polish v3).
///
/// `CalendarMonthGrid` reads `gridDays(for:calendar:)` once per body
/// to lay out 42 cells; getting the leading-blanks count off by one
/// shifts the entire month visually. These tests pin the boundary
/// behaviour we care about most:
///
/// - Always 42 slots out, regardless of month length / DST.
/// - First non-nil slot equals start-of-month.
/// - Leading blank count matches `(weekdayOf1st - firstWeekday + 7) % 7`
///   for both Sunday-first and Monday-first calendars.
/// - Trailing blanks fill the row out to 42.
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

    func test_gridDays_alwaysReturns42Slots() {
        let calendar = gregorian(firstWeekday: 2)
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 5, 15, in: calendar), calendar: calendar)
        XCTAssertEqual(slots.count, 42)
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
    /// calendar 28 days fit on 4 rows (4×7=28) → 28 day slots, 14
    /// trailing blanks, no leading blanks.
    func test_gridDays_feb2026_sundayFirst_noLeadingBlanks() {
        let calendar = gregorian(firstWeekday: 1)
        let slots = CalendarMonthLayout.gridDays(for: date(2026, 2, 1, in: calendar), calendar: calendar)
        XCTAssertNotNil(slots[0])
        XCTAssertEqual(calendar.component(.day, from: slots[0]!), 1)
        // Slots 28..41 must be trailing blanks.
        for i in 28..<42 {
            XCTAssertNil(slots[i], "slot \(i) should be a trailing blank")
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

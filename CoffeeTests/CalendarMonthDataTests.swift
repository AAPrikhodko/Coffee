import XCTest
@testable import Coffee

/// Pure-core tests for `CalendarMonthData.compute` (C52).
///
/// We pin the boundary behaviour the C54 bridge depends on:
///
/// - One day of records → exactly one entry, with the right shape.
/// - Records outside the displayed month / before `registeredAt` /
///   after `now` are filtered out.
/// - The dot cap kicks in at `maxDots`; overflow flag is set when
///   actual count > cap.
/// - Dominant drink-type tie-break is alphabetic so the dot colour
///   doesn't flicker across re-renders.
/// - DST spring-forward doesn't drop or duplicate a day (the legacy
///   implementation used `stride(by: 86400)` and broke here).
final class CalendarMonthDataTests: XCTestCase {

    // MARK: - Fixtures

    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        c.locale = Locale(identifier: "en_US_POSIX")
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        let components = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: y, month: m, day: d, hour: h, minute: min
        )
        return components.date!
    }

    private func record(
        drinkTypeID: String = "espresso",
        date: Date,
        id: UUID = UUID()
    ) -> Record {
        Record(
            id: id,
            userID: "u1",
            drinkTypeID: drinkTypeID,
            drinkSizeID: "ml250",
            price: Money(amount: 100, currencyCode: "RUB"),
            date: date,
            place: .fixture,
            createdAt: date,
            updatedAt: date
        )
    }

    private let displayedMonth = Date(timeIntervalSince1970: 1_745_424_000) // ~Apr 2026
    private let registeredAt = Date(timeIntervalSince1970: 0) // far past
    private let now = Date(timeIntervalSince1970: 4_000_000_000) // far future

    // MARK: - Empty / single-record sanity

    func test_compute_emptyRecords_returnsEmptyDictionary() {
        let result = CalendarMonthData.compute(
            records: [],
            displayedMonth: date(2026, 4, 15),
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertTrue(result.isEmpty)
    }

    func test_compute_singleRecord_returnsSingleDayWithCount1() {
        let r = record(date: date(2026, 4, 8))
        let result = CalendarMonthData.compute(
            records: [r],
            displayedMonth: date(2026, 4, 15),
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertEqual(result.count, 1)
        let day = result[calendar.startOfDay(for: date(2026, 4, 8))]!
        XCTAssertEqual(day.recordCount, 1)
        XCTAssertEqual(day.dotCount, 1)
        XCTAssertFalse(day.hasOverflow)
        XCTAssertEqual(day.dominantDrinkTypeID, "espresso")
    }

    // MARK: - Dot cap + overflow

    func test_compute_threeRecordsSameDay_capsAtMaxDots_noOverflow() {
        let day = date(2026, 4, 10)
        let result = CalendarMonthData.compute(
            records: [
                record(date: day),
                record(date: day),
                record(date: day)
            ],
            displayedMonth: day,
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        let entry = result[calendar.startOfDay(for: day)]!
        XCTAssertEqual(entry.recordCount, 3)
        XCTAssertEqual(entry.dotCount, CalendarMonthData.maxDots)
        XCTAssertFalse(entry.hasOverflow)
    }

    func test_compute_fourRecordsSameDay_dotsCappedAndOverflowSet() {
        let day = date(2026, 4, 11)
        let result = CalendarMonthData.compute(
            records: Array(repeating: record(date: day), count: 4),
            displayedMonth: day,
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        let entry = result[calendar.startOfDay(for: day)]!
        XCTAssertEqual(entry.recordCount, 4)
        XCTAssertEqual(entry.dotCount, CalendarMonthData.maxDots)
        XCTAssertTrue(entry.hasOverflow)
    }

    func test_compute_eightRecordsSameDay_overflowStaysOnDotsCappedAtMax() {
        let day = date(2026, 4, 12)
        let result = CalendarMonthData.compute(
            records: Array(repeating: record(date: day), count: 8),
            displayedMonth: day,
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        let entry = result[calendar.startOfDay(for: day)]!
        XCTAssertEqual(entry.recordCount, 8)
        XCTAssertEqual(entry.dotCount, CalendarMonthData.maxDots)
        XCTAssertTrue(entry.hasOverflow)
    }

    // MARK: - Filtering

    func test_compute_recordsOutsideDisplayedMonth_areExcluded() {
        // Apr 1 0:00 inclusive, May 1 0:00 exclusive (half-open
        // dateInterval). Records from March / May should drop.
        let result = CalendarMonthData.compute(
            records: [
                record(date: date(2026, 3, 31, 23, 59)), // Mar — out
                record(date: date(2026, 4, 1, 0, 1)),    // Apr 1 — in
                record(date: date(2026, 4, 30, 23, 59)), // Apr 30 — in
                record(date: date(2026, 5, 1, 0, 0))     // May 1 — out (== monthInterval.end)
            ],
            displayedMonth: date(2026, 4, 15),
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 2),
            calendar: calendar
        )
        XCTAssertEqual(result.count, 2)
        XCTAssertNotNil(result[calendar.startOfDay(for: date(2026, 4, 1))])
        XCTAssertNotNil(result[calendar.startOfDay(for: date(2026, 4, 30))])
    }

    func test_compute_recordsBeforeRegisteredAt_areExcluded_evenInDisplayedMonth() {
        // User registered mid-month — anything before that date in
        // the same month must drop out (defensive against legacy
        // back-dated records).
        let result = CalendarMonthData.compute(
            records: [
                record(date: date(2026, 4, 5)),  // before registration → drop
                record(date: date(2026, 4, 20))  // after → keep
            ],
            displayedMonth: date(2026, 4, 15),
            registeredAt: date(2026, 4, 15),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertNotNil(result[calendar.startOfDay(for: date(2026, 4, 20))])
    }

    func test_compute_recordsAfterNow_areExcluded() {
        let result = CalendarMonthData.compute(
            records: [
                record(date: date(2026, 4, 10)),  // before now → keep
                record(date: date(2026, 4, 25))   // after now → drop
            ],
            displayedMonth: date(2026, 4, 15),
            registeredAt: date(2026, 1, 1),
            now: date(2026, 4, 20),
            calendar: calendar
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertNotNil(result[calendar.startOfDay(for: date(2026, 4, 10))])
    }

    // MARK: - Dominant drink type

    func test_compute_dominantDrinkType_picksMostFrequent() {
        let day = date(2026, 4, 14)
        let result = CalendarMonthData.compute(
            records: [
                record(drinkTypeID: "espresso",  date: day),
                record(drinkTypeID: "espresso",  date: day),
                record(drinkTypeID: "americano", date: day)
            ],
            displayedMonth: day,
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertEqual(result[calendar.startOfDay(for: day)]?.dominantDrinkTypeID, "espresso")
    }

    func test_compute_dominantDrinkType_tieBreakAlphabetically() {
        // Two each of "americano" and "espresso" — alphabetic asc
        // wins → "americano".
        let day = date(2026, 4, 14)
        let result = CalendarMonthData.compute(
            records: [
                record(drinkTypeID: "espresso",  date: day),
                record(drinkTypeID: "americano", date: day),
                record(drinkTypeID: "espresso",  date: day),
                record(drinkTypeID: "americano", date: day)
            ],
            displayedMonth: day,
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertEqual(result[calendar.startOfDay(for: day)]?.dominantDrinkTypeID, "americano")
    }

    func test_compute_dominantDrinkType_isDeterministicAcrossInputOrder() {
        let day = date(2026, 4, 14)
        let r1 = record(drinkTypeID: "americano", date: day)
        let r2 = record(drinkTypeID: "espresso",  date: day)
        let resultAB = CalendarMonthData.compute(
            records: [r1, r2],
            displayedMonth: day,
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        let resultBA = CalendarMonthData.compute(
            records: [r2, r1],
            displayedMonth: day,
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertEqual(
            resultAB[calendar.startOfDay(for: day)]?.dominantDrinkTypeID,
            resultBA[calendar.startOfDay(for: day)]?.dominantDrinkTypeID
        )
    }

    // MARK: - Multi-day spread

    func test_compute_multipleDays_returnedSeparately() {
        let result = CalendarMonthData.compute(
            records: [
                record(date: date(2026, 4, 5)),
                record(date: date(2026, 4, 5)),
                record(date: date(2026, 4, 12)),
                record(date: date(2026, 4, 28))
            ],
            displayedMonth: date(2026, 4, 15),
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result[calendar.startOfDay(for: date(2026, 4, 5))]?.recordCount, 2)
        XCTAssertEqual(result[calendar.startOfDay(for: date(2026, 4, 12))]?.recordCount, 1)
        XCTAssertEqual(result[calendar.startOfDay(for: date(2026, 4, 28))]?.recordCount, 1)
    }

    // MARK: - DST safety

    func test_compute_acrossDSTSpringForward_doesNotMergeOrLoseDays() {
        // US/Pacific spring-forward 2026: Sun Mar 8 02:00 → 03:00.
        // Two records: Mar 7 + Mar 8 noon. With naive 86400-step
        // bucketing they'd collapse onto one day. With Calendar
        // startOfDay they stay separate.
        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        pacific.locale = Locale(identifier: "en_US_POSIX")

        let mar7 = DateComponents(
            calendar: pacific, timeZone: pacific.timeZone,
            year: 2026, month: 3, day: 7, hour: 12
        ).date!
        let mar8 = DateComponents(
            calendar: pacific, timeZone: pacific.timeZone,
            year: 2026, month: 3, day: 8, hour: 12
        ).date!
        let displayed = DateComponents(
            calendar: pacific, timeZone: pacific.timeZone,
            year: 2026, month: 3, day: 15
        ).date!

        let result = CalendarMonthData.compute(
            records: [record(date: mar7), record(date: mar8)],
            displayedMonth: displayed,
            registeredAt: Date.distantPast,
            now: Date.distantFuture,
            calendar: pacific
        )
        XCTAssertEqual(result.count, 2,
            "DST day must not collapse with its neighbour")
    }

    // MARK: - Custom drink-type ids (UUID-shaped)

    func test_compute_customDrinkTypeID_isReturnedAsDominant() {
        let customID = UUID().uuidString
        let day = date(2026, 4, 9)
        let result = CalendarMonthData.compute(
            records: [
                record(drinkTypeID: customID, date: day),
                record(drinkTypeID: "espresso", date: day),
                record(drinkTypeID: customID, date: day)
            ],
            displayedMonth: day,
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertEqual(result[calendar.startOfDay(for: day)]?.dominantDrinkTypeID, customID)
    }

    // MARK: - Day-key normalisation

    func test_compute_dayKey_isAlwaysStartOfDay_regardlessOfRecordHour() {
        // Two records same calendar day, different hours — must
        // bucket together under a single startOfDay key.
        let result = CalendarMonthData.compute(
            records: [
                record(date: date(2026, 4, 9, 7, 30)),
                record(date: date(2026, 4, 9, 18, 45))
            ],
            displayedMonth: date(2026, 4, 9),
            registeredAt: date(2026, 1, 1),
            now: date(2026, 5, 1),
            calendar: calendar
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(
            result[calendar.startOfDay(for: date(2026, 4, 9, 7, 30))]?.recordCount,
            2
        )
    }
}

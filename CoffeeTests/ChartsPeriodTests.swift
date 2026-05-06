import XCTest
@testable import Coffee

final class ChartsPeriodTests: XCTestCase {

    // MARK: - Reference dates

    /// Pinned reference instant for every test.
    /// 2026-04-30T12:00:00Z = Thursday in Gregorian/UTC.
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)

    /// Old enough to never collide with the registration floor in
    /// "this week / this month / this year" tests.
    private static let registeredAtFar = Date(timeIntervalSince1970: 1_577_836_800) // 2020-01-01

    /// Gregorian + UTC + Sunday-as-firstWeekday so weekday math is
    /// deterministic across machines / locales.
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1 // Sunday
        return cal
    }()

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = hour
        return Self.calendar.date(from: comps)!
    }

    // MARK: - interval(...)

    func test_interval_thisWeek_isCappedToNow() {
        let interval = ChartsPeriod.thisWeek.interval(
            now: Self.now,
            registeredAt: Self.registeredAtFar,
            calendar: Self.calendar
        )
        // 2026-04-30 is Thursday; firstWeekday=Sunday → week starts Apr 26.
        XCTAssertEqual(Self.calendar.component(.day, from: interval.start), 26)
        XCTAssertEqual(Self.calendar.component(.month, from: interval.start), 4)
        XCTAssertEqual(interval.end, Self.now)
    }

    func test_interval_thisMonth_startsAtFirstOfMonth() {
        let interval = ChartsPeriod.thisMonth.interval(
            now: Self.now,
            registeredAt: Self.registeredAtFar,
            calendar: Self.calendar
        )
        XCTAssertEqual(Self.calendar.component(.day, from: interval.start), 1)
        XCTAssertEqual(Self.calendar.component(.month, from: interval.start), 4)
        XCTAssertEqual(Self.calendar.component(.year, from: interval.start), 2026)
        XCTAssertEqual(interval.end, Self.now)
    }

    func test_interval_thisYear_startsJan1() {
        let interval = ChartsPeriod.thisYear.interval(
            now: Self.now,
            registeredAt: Self.registeredAtFar,
            calendar: Self.calendar
        )
        XCTAssertEqual(Self.calendar.component(.month, from: interval.start), 1)
        XCTAssertEqual(Self.calendar.component(.day, from: interval.start), 1)
        XCTAssertEqual(interval.end, Self.now)
    }

    func test_interval_allTime_spansRegistrationToNow() {
        let registered = makeDate(2024, 6, 1)
        let interval = ChartsPeriod.allTime.interval(
            now: Self.now,
            registeredAt: registered,
            calendar: Self.calendar
        )
        XCTAssertEqual(interval.start, registered)
        XCTAssertEqual(interval.end, Self.now)
    }

    func test_interval_custom_endIsCappedToNow() {
        let start = makeDate(2026, 4, 1)
        let end = makeDate(2027, 1, 1) // future
        let interval = ChartsPeriod.custom(start: start, end: end).interval(
            now: Self.now,
            registeredAt: Self.registeredAtFar,
            calendar: Self.calendar
        )
        XCTAssertEqual(interval.start, start)
        XCTAssertEqual(interval.end, Self.now)
    }

    func test_interval_custom_startIsFlooredOnRegistration() {
        let registered = makeDate(2026, 4, 15)
        let interval = ChartsPeriod.custom(start: makeDate(2024, 1, 1), end: makeDate(2026, 4, 30)).interval(
            now: Self.now,
            registeredAt: registered,
            calendar: Self.calendar
        )
        XCTAssertEqual(interval.start, registered)
    }

    func test_interval_thisYear_isFlooredForFreshAccount() {
        // Account that joined on 2026-04-25, picking "this year"
        // shouldn't show "Jan 1 → now" — show "registration → now".
        let registered = makeDate(2026, 4, 25)
        let interval = ChartsPeriod.thisYear.interval(
            now: Self.now,
            registeredAt: registered,
            calendar: Self.calendar
        )
        XCTAssertEqual(interval.start, registered)
    }

    func test_interval_custom_vacuousRangeCollapsesToInstant() {
        // end < start after capping → returns single-instant interval
        let start = makeDate(2026, 5, 1)
        let end = makeDate(2026, 4, 1) // before start
        let interval = ChartsPeriod.custom(start: start, end: end).interval(
            now: Self.now,
            registeredAt: Self.registeredAtFar,
            calendar: Self.calendar
        )
        XCTAssertEqual(interval.duration, 0)
    }

    // MARK: - step(...)

    func test_step_thisWeek_alwaysWeek() {
        let step = ChartsPeriod.thisWeek.step(
            now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar
        )
        XCTAssertEqual(step, .week)
    }

    func test_step_thisMonth_alwaysMonth() {
        let step = ChartsPeriod.thisMonth.step(
            now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar
        )
        XCTAssertEqual(step, .month)
    }

    func test_step_thisYear_alwaysYear() {
        let step = ChartsPeriod.thisYear.step(
            now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar
        )
        XCTAssertEqual(step, .year)
    }

    func test_step_custom_below14Days_isWeek() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 4, 1), end: makeDate(2026, 4, 13))
        XCTAssertEqual(p.step(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar), .week)
    }

    func test_step_custom_exactly14Days_isMonth() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 4, 1), end: makeDate(2026, 4, 14))
        XCTAssertEqual(p.step(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar), .month)
    }

    func test_step_custom_below84Days_isMonth() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 1, 1), end: makeDate(2026, 3, 24)) // 83 days
        XCTAssertEqual(p.step(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar), .month)
    }

    func test_step_custom_exactly84Days_isYear() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 1, 1), end: makeDate(2026, 3, 25)) // 84 days
        XCTAssertEqual(p.step(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar), .year)
    }

    func test_step_allTime_derivesFromInterval() {
        // Account joined 2 days ago → step = week
        let registered = Self.calendar.date(byAdding: .day, value: -2, to: Self.now)!
        XCTAssertEqual(ChartsPeriod.allTime.step(now: Self.now, registeredAt: registered, calendar: Self.calendar), .week)
        // Joined 200 days ago → step = year
        let oldRegistered = Self.calendar.date(byAdding: .day, value: -200, to: Self.now)!
        XCTAssertEqual(ChartsPeriod.allTime.step(now: Self.now, registeredAt: oldRegistered, calendar: Self.calendar), .year)
    }

    // MARK: - previous(...)

    func test_previous_thisWeek_isPreviousFullWeek() {
        let prev = ChartsPeriod.thisWeek.previous(
            now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar
        )
        guard case .custom(let start, let end) = prev else {
            XCTFail("Expected custom prev period")
            return
        }
        // This week starts Sun Apr 26 → prev week is Apr 19-25.
        XCTAssertEqual(Self.calendar.component(.day, from: start), 19)
        XCTAssertEqual(Self.calendar.component(.day, from: end), 25)
        XCTAssertEqual(Self.calendar.component(.month, from: start), 4)
    }

    func test_previous_thisMonth_isFullPreviousMonth() {
        let prev = ChartsPeriod.thisMonth.previous(
            now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar
        )
        guard case .custom(let start, let end) = prev else {
            XCTFail("Expected custom prev period")
            return
        }
        XCTAssertEqual(Self.calendar.component(.month, from: start), 3)
        XCTAssertEqual(Self.calendar.component(.day, from: start), 1)
        XCTAssertEqual(Self.calendar.component(.day, from: end), 31)
    }

    func test_previous_thisYear_isFullPreviousYear() {
        let prev = ChartsPeriod.thisYear.previous(
            now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar
        )
        guard case .custom(let start, let end) = prev else {
            XCTFail("Expected custom prev period")
            return
        }
        XCTAssertEqual(Self.calendar.component(.year, from: start), 2025)
        XCTAssertEqual(Self.calendar.component(.month, from: start), 1)
        XCTAssertEqual(Self.calendar.component(.day, from: start), 1)
        XCTAssertEqual(Self.calendar.component(.year, from: end), 2025)
        XCTAssertEqual(Self.calendar.component(.month, from: end), 12)
        XCTAssertEqual(Self.calendar.component(.day, from: end), 31)
    }

    func test_previous_floorsBeforeRegistration() {
        // Registered 2026-04-25 → prev month would be March 2026, all
        // before registration → nil.
        let registered = makeDate(2026, 4, 25)
        let prev = ChartsPeriod.thisMonth.previous(
            now: Self.now, registeredAt: registered, calendar: Self.calendar
        )
        XCTAssertNil(prev)
    }

    func test_previous_allTime_isNil() {
        let prev = ChartsPeriod.allTime.previous(
            now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar
        )
        XCTAssertNil(prev)
    }

    func test_previous_customFullMonth_isPreviousFullMonth() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 3, 1), end: makeDate(2026, 3, 31))
        let prev = p.previous(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar)
        guard case .custom(let start, let end) = prev else {
            XCTFail("Expected custom prev period")
            return
        }
        XCTAssertEqual(Self.calendar.component(.month, from: start), 2)
        XCTAssertEqual(Self.calendar.component(.day, from: start), 1)
        XCTAssertEqual(Self.calendar.component(.day, from: end), 28) // 2026 not a leap year
    }

    func test_previous_customFullYear_isPreviousFullYear() {
        let p = ChartsPeriod.custom(start: makeDate(2024, 1, 1), end: makeDate(2024, 12, 31))
        let prev = p.previous(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar)
        guard case .custom(let start, let end) = prev else {
            XCTFail("Expected custom prev period")
            return
        }
        XCTAssertEqual(Self.calendar.component(.year, from: start), 2023)
        XCTAssertEqual(Self.calendar.component(.month, from: start), 1)
        XCTAssertEqual(Self.calendar.component(.day, from: start), 1)
        XCTAssertEqual(Self.calendar.component(.year, from: end), 2023)
        XCTAssertEqual(Self.calendar.component(.month, from: end), 12)
        XCTAssertEqual(Self.calendar.component(.day, from: end), 31)
    }

    func test_previous_customArbitrary_slidesByOwnLength() {
        // Apr 1-10 (10 days) → prev = Mar 22-31
        let p = ChartsPeriod.custom(start: makeDate(2026, 4, 1), end: makeDate(2026, 4, 10))
        let prev = p.previous(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar)
        guard case .custom(let start, let end) = prev else {
            XCTFail("Expected custom prev period")
            return
        }
        XCTAssertEqual(Self.calendar.component(.month, from: start), 3)
        XCTAssertEqual(Self.calendar.component(.day, from: start), 22)
        XCTAssertEqual(Self.calendar.component(.month, from: end), 3)
        XCTAssertEqual(Self.calendar.component(.day, from: end), 31)
    }

    // MARK: - next(...)

    func test_next_thisPresetsAreNil() {
        for preset: ChartsPeriod in [.thisWeek, .thisMonth, .thisYear, .allTime] {
            XCTAssertNil(preset.next(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar))
        }
    }

    func test_next_customFullMonth_isFollowingFullMonth_cappedOnNow() {
        // Feb 2026 (full month) → next = March 2026 (full month, ends Mar 31, before now=Apr 30).
        let p = ChartsPeriod.custom(start: makeDate(2026, 2, 1), end: makeDate(2026, 2, 28))
        let next = p.next(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar)
        guard case .custom(let start, let end) = next else {
            XCTFail("Expected custom next period")
            return
        }
        XCTAssertEqual(Self.calendar.component(.month, from: start), 3)
        XCTAssertEqual(Self.calendar.component(.day, from: start), 1)
        XCTAssertEqual(Self.calendar.component(.month, from: end), 3)
        XCTAssertEqual(Self.calendar.component(.day, from: end), 31)
    }

    func test_next_customFullMonth_cappedOnNow_whenNowIsMidMonth() {
        // March 2026 → next = April 2026, but now (Apr 30 12:00) lies
        // inside April → end is min(Apr 30 00:00, now) = Apr 30 00:00.
        let p = ChartsPeriod.custom(start: makeDate(2026, 3, 1), end: makeDate(2026, 3, 31))
        let next = p.next(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar)
        guard case .custom(let start, let end) = next else {
            XCTFail("Expected custom next period")
            return
        }
        XCTAssertEqual(Self.calendar.component(.month, from: start), 4)
        XCTAssertEqual(Self.calendar.component(.day, from: start), 1)
        XCTAssertLessThanOrEqual(end, Self.now)
        XCTAssertEqual(Self.calendar.component(.month, from: end), 4)
    }

    func test_next_customArbitrary_slidesAfterEnd() {
        // Apr 1-10 → next = Apr 11-20
        let p = ChartsPeriod.custom(start: makeDate(2026, 4, 1), end: makeDate(2026, 4, 10))
        let next = p.next(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar)
        guard case .custom(let start, let end) = next else {
            XCTFail("Expected custom next period")
            return
        }
        XCTAssertEqual(Self.calendar.component(.day, from: start), 11)
        XCTAssertEqual(Self.calendar.component(.day, from: end), 20)
    }

    func test_next_returnsNil_whenStartWouldBeInFuture() {
        // Period ending on now-day → next would start Apr 31 / May 1 → future → nil.
        let p = ChartsPeriod.custom(start: makeDate(2026, 4, 29), end: makeDate(2026, 4, 30))
        let next = p.next(now: Self.now, registeredAt: Self.registeredAtFar, calendar: Self.calendar)
        XCTAssertNil(next)
    }

    // MARK: - chipPresentation(...)

    private static let englishLocale = Locale(identifier: "en_US_POSIX")

    private func presentation(_ period: ChartsPeriod) -> ChartsPeriod.ChipPresentation {
        period.chipPresentation(
            now: Self.now,
            registeredAt: Self.registeredAtFar,
            calendar: Self.calendar,
            locale: Self.englishLocale
        )
    }

    private func literal(_ period: ChartsPeriod) -> String? {
        if case .literal(let s) = presentation(period) { return s }
        return nil
    }

    func test_chipPresentation_presets_returnLocalizedKeys() {
        XCTAssertEqual(presentation(.thisWeek), .localizedKey("charts.period.thisWeek"))
        XCTAssertEqual(presentation(.thisMonth), .localizedKey("charts.period.thisMonth"))
        XCTAssertEqual(presentation(.thisYear), .localizedKey("charts.period.thisYear"))
        XCTAssertEqual(presentation(.allTime), .localizedKey("charts.period.allTime"))
    }

    func test_chipPresentation_customFullMonth_currentYear_omitsYear() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 3, 1), end: makeDate(2026, 3, 31))
        XCTAssertEqual(literal(p), "Mar")
    }

    func test_chipPresentation_customFullMonth_otherYear_includesYear() {
        let p = ChartsPeriod.custom(start: makeDate(2024, 3, 1), end: makeDate(2024, 3, 31))
        XCTAssertEqual(literal(p), "Mar 2024")
    }

    func test_chipPresentation_customFullYear_singleYear() {
        let p = ChartsPeriod.custom(start: makeDate(2024, 1, 1), end: makeDate(2024, 12, 31))
        XCTAssertEqual(literal(p), "2024")
    }

    func test_chipPresentation_customFullYear_multiYear() {
        let p = ChartsPeriod.custom(start: makeDate(2023, 1, 1), end: makeDate(2024, 12, 31))
        XCTAssertEqual(literal(p), "2023 - 2024")
    }

    func test_chipPresentation_customFullMonth_multiMonth_sameYear_currentYear() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 2, 1), end: makeDate(2026, 4, 30))
        XCTAssertEqual(literal(p), "Feb - Apr")
    }

    func test_chipPresentation_arbitrary_sameMonth_currentYear() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 4, 1), end: makeDate(2026, 4, 5))
        XCTAssertEqual(literal(p), "1 - 5 Apr")
    }

    func test_chipPresentation_arbitrary_crossMonth_sameYear_currentYear_omitsYear() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 4, 1), end: makeDate(2026, 5, 5))
        XCTAssertEqual(literal(p), "1 Apr - 5 May")
    }

    func test_chipPresentation_arbitrary_crossYear_includesBothYears() {
        let p = ChartsPeriod.custom(start: makeDate(2024, 12, 25), end: makeDate(2025, 1, 5))
        XCTAssertEqual(literal(p), "25 Dec 2024 - 5 Jan 2025")
    }

    func test_chipPresentation_arbitrary_singleDay_currentYear_omitsYear() {
        let p = ChartsPeriod.custom(start: makeDate(2026, 4, 5), end: makeDate(2026, 4, 5))
        XCTAssertEqual(literal(p), "5 Apr")
    }

    func test_chipPresentation_arbitrary_singleDay_priorYear_includesYear() {
        let p = ChartsPeriod.custom(start: makeDate(2024, 4, 5), end: makeDate(2024, 4, 5))
        XCTAssertEqual(literal(p), "5 Apr 2024")
    }

    // MARK: - Codable round-trip

    func test_codable_roundTrip() throws {
        let cases: [ChartsPeriod] = [
            .thisWeek, .thisMonth, .thisYear, .allTime,
            .custom(start: makeDate(2026, 4, 1), end: makeDate(2026, 4, 30))
        ]
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for period in cases {
            let data = try encoder.encode(period)
            let decoded = try decoder.decode(ChartsPeriod.self, from: data)
            XCTAssertEqual(decoded, period)
        }
    }
}

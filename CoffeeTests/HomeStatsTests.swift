import XCTest
@testable import Coffee

final class HomeStatsTests: XCTestCase {

    // MARK: - Helpers

    /// Reference "now" used by every test. We pin it to a fixed
    /// timestamp so the rolling 10-day and 365-day windows are stable
    /// across machines / wall-clocks.
    /// 2026-04-26T12:00:00Z — matches the rest of the suite's
    /// reference dates.
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)

    /// Gregorian + UTC calendar so date-math is deterministic in CI.
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    private func record(
        amount: Decimal,
        currency: String,
        date: Date = HomeStatsTests.now
    ) -> Record {
        Record.fixture(
            price: Money(amount: amount, currencyCode: currency),
            date: date
        )
    }

    // MARK: - includesConvertedSpend (C113)

    func test_includesConvertedSpend_foreignPaidRecord() {
        XCTAssertTrue(HomeStats.includesConvertedSpend(
            records: [record(amount: 4, currency: "EUR"), record(amount: 3, currency: "USD")],
            baseCurrencyCode: "eur"
        ))
    }

    func test_includesConvertedSpend_ignoresBaseAndFreeRecords() {
        XCTAssertFalse(HomeStats.includesConvertedSpend(
            records: [record(amount: 4, currency: "EUR"), record(amount: 0, currency: "USD")],
            baseCurrencyCode: "EUR"
        ))
    }

    private func snapshot(rates: [String: Decimal] = [
        "USD": Decimal(string: "1.10")!,
        "JPY": Decimal(string: "165.00")!,
        "RUB": Decimal(string: "100.00")!
    ]) -> FXSnapshot {
        FXSnapshot(
            date: Self.now,
            base: "EUR",
            fetchedAt: Self.now,
            source: "test",
            rates: rates
        )
    }

    private func compute(
        _ records: [Record],
        base: String = "USD",
        snapshot: FXSnapshot? = nil,
        now: Date = HomeStatsTests.now,
        calendar: Calendar = HomeStatsTests.calendar
    ) -> HomeStats {
        HomeStats.compute(
            records: records,
            baseCurrencyCode: base,
            snapshot: snapshot,
            now: now,
            calendar: calendar
        )
    }

    // MARK: - Lifetime

    func test_compute_emptyRecords_returnsZero() {
        let stats = compute([], snapshot: snapshot())
        XCTAssertEqual(stats.cupsCount, 0)
        XCTAssertEqual(stats.totalSpent, Money.zero(in: "USD"))
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
        XCTAssertEqual(stats.cupsLast10Days, 0)
        XCTAssertEqual(stats.spentLast365Days, Money.zero(in: "USD"))
        // Series is always 10 buckets, even when empty.
        XCTAssertEqual(stats.cupsLast10DaysSeries, Array(repeating: 0, count: 10))
        // No previous-window data → no comparable change.
        XCTAssertNil(stats.cupsLast10DaysChangePercent)
    }

    func test_compute_sameCurrency_sumsExactly() {
        let records = [
            record(amount: Decimal(string: "3.50")!, currency: "USD"),
            record(amount: Decimal(string: "4.25")!, currency: "USD"),
        ]
        let stats = compute(records)
        XCTAssertEqual(stats.cupsCount, 2)
        XCTAssertEqual(stats.totalSpent.currencyCode, "USD")
        XCTAssertEqual(stats.totalSpent.amount, Decimal(string: "7.75"))
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
    }

    func test_compute_mixedCurrencies_convertsViaSnapshot() {
        // EUR base. USD record at rate 1.10 → $1.10 == €1.00.
        // 5.50 USD → 5.00 EUR. Rate JPY 165 → 330 JPY = 2 EUR.
        let records = [
            record(amount: Decimal(string: "5.50")!, currency: "USD"),
            record(amount: Decimal(string: "330")!, currency: "JPY"),
        ]
        let stats = compute(records, base: "EUR", snapshot: snapshot())
        XCTAssertEqual(stats.cupsCount, 2)
        XCTAssertEqual(stats.totalSpent.currencyCode, "EUR")
        XCTAssertEqual(stats.totalSpent.amount, Decimal(7))
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
    }

    func test_compute_baseCurrencyEqualsRecordCurrency_skipsConversion() {
        let records = [record(amount: Decimal(string: "2.50")!, currency: "EUR")]
        let stats = compute(records, base: "EUR", snapshot: snapshot())
        XCTAssertEqual(stats.totalSpent.amount, Decimal(string: "2.50"))
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
    }

    func test_compute_unknownCurrency_countsAsUnconverted() {
        let records = [
            record(amount: Decimal(string: "10")!, currency: "XYZ"),
            record(amount: Decimal(string: "5")!, currency: "USD"),
        ]
        let stats = compute(records, snapshot: snapshot())
        XCTAssertEqual(stats.cupsCount, 2)
        XCTAssertEqual(stats.totalSpent.amount, Decimal(string: "5"))
        XCTAssertEqual(stats.unconvertedRecordsCount, 1)
    }

    func test_compute_noSnapshot_onlySameCurrencyContributes() {
        let records = [
            record(amount: Decimal(string: "1")!, currency: "USD"),
            record(amount: Decimal(string: "100")!, currency: "JPY"),
            record(amount: Decimal(string: "2")!, currency: "USD"),
        ]
        let stats = compute(records)
        XCTAssertEqual(stats.totalSpent.amount, Decimal(3))
        XCTAssertEqual(stats.unconvertedRecordsCount, 1)
    }

    func test_compute_uppercasesBaseCode() {
        let records = [record(amount: Decimal(string: "1")!, currency: "USD")]
        let stats = compute(records, base: "usd")
        XCTAssertEqual(stats.totalSpent.currencyCode, "USD")
    }

    // MARK: - Trends — last 10 days (count + series + change)

    /// Day offset utility — produces a date that is `daysAgo` calendar
    /// days before `now`, anchored at the same start-of-day. Lets
    /// tests express "8 days ago" without doing arithmetic on
    /// `addingTimeInterval`, which is hour-of-day sensitive and gets
    /// wrong on DST days.
    private func dayOffset(_ daysAgo: Int) -> Date {
        Self.calendar.date(byAdding: .day, value: -daysAgo, to: Self.now)!
    }

    func test_compute_cupsLast10Days_includesRecentRecord() {
        let recent = record(amount: 1, currency: "USD", date: dayOffset(1))
        XCTAssertEqual(compute([recent]).cupsLast10Days, 1)
    }

    func test_compute_cupsLast10Days_includesNineDaysAgoEdgeOfWindow() {
        // Calendar-day window is [today − 9 … today], so a record
        // dated 9 calendar days ago is the *oldest* inclusive day.
        let edge = record(amount: 1, currency: "USD", date: dayOffset(9))
        XCTAssertEqual(compute([edge]).cupsLast10Days, 1)
    }

    func test_compute_cupsLast10Days_excludesTenDaysAgo() {
        // 10 calendar days ago falls into the *previous* window. This
        // is a deliberate semantics tightening over the old time-based
        // boundary so that `cupsLast10Days == series.reduce(0, +)`.
        let prev = record(amount: 1, currency: "USD", date: dayOffset(10))
        let stats = compute([prev])
        XCTAssertEqual(stats.cupsLast10Days, 0)
    }

    func test_compute_cupsLast10Days_excludesOlderRecords() {
        let old = record(amount: 1, currency: "USD", date: dayOffset(20))
        XCTAssertEqual(compute([old]).cupsLast10Days, 0)
    }

    func test_compute_cupsLast10Days_excludesFutureRecords() {
        // Edited records can briefly carry future dates while typing.
        // They must not bleed into the window or the sparkline.
        let future = record(
            amount: 1, currency: "USD",
            date: Self.now.addingTimeInterval(86_400)
        )
        let stats = compute([future])
        XCTAssertEqual(stats.cupsLast10Days, 0)
        XCTAssertEqual(stats.cupsLast10DaysSeries, Array(repeating: 0, count: 10))
    }

    func test_compute_cupsLast10Days_independentOfFXAvailability() {
        // Cups must be counted even when the snapshot is missing and
        // the record's currency is foreign — period membership is
        // purely temporal.
        let foreign = record(amount: 1, currency: "JPY", date: dayOffset(2))
        XCTAssertEqual(compute([foreign]).cupsLast10Days, 1)
    }

    func test_compute_cupsLast10DaysSeries_bucketsByCalendarDay() {
        // Place records on three distinct days inside the window,
        // and one outside. Series is oldest-first: index 9 = today.
        let today = record(amount: 1, currency: "USD", date: Self.now)
        let yesterday = record(amount: 1, currency: "USD", date: dayOffset(1))
        let yesterday2 = record(amount: 1, currency: "USD", date: dayOffset(1))
        let nineDaysAgo = record(amount: 1, currency: "USD", date: dayOffset(9))
        let tenDaysAgo = record(amount: 1, currency: "USD", date: dayOffset(10))

        let stats = compute([today, yesterday, yesterday2, nineDaysAgo, tenDaysAgo])
        // index 0 = day −9, index 9 = today.
        var expected = Array(repeating: 0, count: 10)
        expected[0] = 1 // 9 days ago
        expected[8] = 2 // 1 day ago
        expected[9] = 1 // today
        XCTAssertEqual(stats.cupsLast10DaysSeries, expected)
        XCTAssertEqual(stats.cupsLast10Days, 4)
        // Sum invariant: cupsLast10Days must equal series sum.
        XCTAssertEqual(stats.cupsLast10Days, stats.cupsLast10DaysSeries.reduce(0, +))
    }

    func test_compute_cupsLast10DaysChangePercent_positive() {
        // 4 cups in the current window, 2 in the previous → +100%.
        let recent = (0..<4).map { _ in
            record(amount: 1, currency: "USD", date: dayOffset(1))
        }
        let prior = (0..<2).map { _ in
            record(amount: 1, currency: "USD", date: dayOffset(15))
        }
        let stats = compute(recent + prior)
        XCTAssertEqual(stats.cupsLast10Days, 4)
        XCTAssertEqual(stats.cupsLast10DaysChangePercent ?? .nan, 100, accuracy: 0.0001)
    }

    func test_compute_cupsLast10DaysChangePercent_negative() {
        // 1 cup current, 4 previous → −75%.
        let recent = record(amount: 1, currency: "USD", date: dayOffset(2))
        let prior = (0..<4).map { _ in
            record(amount: 1, currency: "USD", date: dayOffset(15))
        }
        let stats = compute([recent] + prior)
        XCTAssertEqual(stats.cupsLast10DaysChangePercent ?? .nan, -75, accuracy: 0.0001)
    }

    func test_compute_cupsLast10DaysChangePercent_nilWhenPrevWindowEmpty() {
        // No baseline → can't divide by zero. Nil signals the UI to
        // hide the pill rather than show "+∞%".
        let recent = record(amount: 1, currency: "USD", date: dayOffset(2))
        XCTAssertNil(compute([recent]).cupsLast10DaysChangePercent)
    }

    func test_compute_cupsLast10DaysChangePercent_zeroWhenWindowsMatch() {
        // Equal counts in both windows → exactly 0% (renders as "+0%"
        // via the UI's positive-treatment of zero).
        let recent = record(amount: 1, currency: "USD", date: dayOffset(2))
        let prior = record(amount: 1, currency: "USD", date: dayOffset(15))
        XCTAssertEqual(compute([recent, prior]).cupsLast10DaysChangePercent ?? .nan, 0, accuracy: 0.0001)
    }

    func test_compute_cupsLast10DaysChangePercent_excludesAncientPrior() {
        // Records older than 19 calendar days don't count toward the
        // previous window either — they're just lifetime.
        let recent = record(amount: 1, currency: "USD", date: dayOffset(2))
        let ancient = record(amount: 1, currency: "USD", date: dayOffset(50))
        let stats = compute([recent, ancient])
        XCTAssertEqual(stats.cupsCount, 2)
        XCTAssertNil(stats.cupsLast10DaysChangePercent)
    }

    // MARK: - Trends — last 365 days

    func test_compute_spentLast365Days_includesRecentRecord() {
        let recent = record(
            amount: Decimal(string: "3.50")!, currency: "USD",
            date: Self.now.addingTimeInterval(-30 * 86_400)
        )
        XCTAssertEqual(compute([recent]).spentLast365Days.amount, Decimal(string: "3.50"))
    }

    func test_compute_spentLast365Days_includesRecordOnExactBoundary() {
        // Record dated *exactly* 365 days before now must be included.
        // Calendar arithmetic, not naive seconds, so DST can't push
        // it out.
        let onBoundary = record(
            amount: Decimal(string: "4.00")!, currency: "USD",
            date: Self.calendar.date(byAdding: .day, value: -365, to: Self.now)!
        )
        XCTAssertEqual(compute([onBoundary]).spentLast365Days.amount, Decimal(4))
    }

    func test_compute_spentLast365Days_excludesOlderRecord() {
        let old = record(
            amount: Decimal(string: "9.99")!, currency: "USD",
            date: Self.calendar.date(byAdding: .day, value: -366, to: Self.now)!
        )
        let stats = compute([old])
        XCTAssertEqual(stats.spentLast365Days.amount, Decimal(0))
        // Lifetime still counts it.
        XCTAssertEqual(stats.totalSpent.amount, Decimal(string: "9.99"))
    }

    func test_compute_spentLast365Days_excludesFutureRecords() {
        // Edited records can briefly carry future dates while typing.
        // They must not bleed into the rolling window.
        let future = record(
            amount: 1, currency: "USD",
            date: Self.now.addingTimeInterval(86_400)
        )
        XCTAssertEqual(compute([future]).spentLast365Days.amount, Decimal(0))
    }

    func test_compute_spentLast365Days_convertsForeignCurrency() {
        // 5.50 USD inside the 365-day window → 5.00 EUR via snapshot.
        let usd = record(
            amount: Decimal(string: "5.50")!, currency: "USD",
            date: Self.now.addingTimeInterval(-100 * 86_400)
        )
        let stats = compute([usd], base: "EUR", snapshot: snapshot())
        XCTAssertEqual(stats.spentLast365Days.amount, Decimal(5))
        XCTAssertEqual(stats.spentLast365Days.currencyCode, "EUR")
    }

    func test_compute_spentLast365Days_unconvertedDoNotContribute() {
        // No snapshot → JPY record can't convert. Window total stays
        // at zero, but the record is still counted in the lifetime
        // unconverted bucket.
        let foreignInWindow = record(
            amount: Decimal(string: "330")!, currency: "JPY",
            date: Self.now.addingTimeInterval(-50 * 86_400)
        )
        let stats = compute([foreignInWindow], base: "EUR")
        XCTAssertEqual(stats.spentLast365Days.amount, Decimal(0))
        XCTAssertEqual(stats.unconvertedRecordsCount, 1)
    }

    func test_compute_spentLast365Days_spansCalendarYears() {
        // Critical regression: the previous semantics counted only
        // the *current calendar year*, so a record from
        // 11 months ago (last December) wouldn't appear in January
        // — totally counter-intuitive. Rolling-365 must include it.
        let elevenMonthsAgo = record(
            amount: Decimal(string: "7.00")!, currency: "USD",
            date: Self.calendar.date(byAdding: .day, value: -330, to: Self.now)!
        )
        XCTAssertEqual(compute([elevenMonthsAgo]).spentLast365Days.amount, Decimal(7))
    }

    // MARK: - Cross-period invariants

    func test_compute_rolling365NeverExceedsLifetime() {
        let r1 = record(
            amount: 5, currency: "USD",
            date: Self.calendar.date(byAdding: .day, value: -500, to: Self.now)!
        )
        let r2 = record(
            amount: 3, currency: "USD",
            date: Self.calendar.date(byAdding: .day, value: -50, to: Self.now)!
        )
        let stats = compute([r1, r2])
        XCTAssertEqual(stats.totalSpent.amount, Decimal(8))
        XCTAssertEqual(stats.spentLast365Days.amount, Decimal(3))
        XCTAssertLessThanOrEqual(stats.spentLast365Days.amount, stats.totalSpent.amount)
    }
}

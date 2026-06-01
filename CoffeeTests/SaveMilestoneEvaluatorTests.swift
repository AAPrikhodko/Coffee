import XCTest
@testable import Coffee

/// C98 — pure-core tests for the save-milestone decision engine.
///
/// All tests pin a UTC `Calendar` and a fixed `now` so streak math
/// and `expensive` month-keying don't drift across CI runners /
/// timezones.
final class SaveMilestoneEvaluatorTests: XCTestCase {

    // MARK: - Reference clock + calendar

    /// 2026-06-01T12:00:00Z.
    private static let now = Date(timeIntervalSince1970: 1_780_660_800)

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    // MARK: - Helpers

    /// Days offset from `now` (negative = past).
    private static func date(daysAgo: Int) -> Date {
        calendar.date(byAdding: .day, value: -daysAgo, to: now)!
    }

    private func place(
        id: UUID = UUID(),
        name: String? = "Monmouth Coffee",
        countryCode: String? = "GB"
    ) -> Location.Place {
        Location.Place(
            id: id,
            name: name,
            coordinates: Location.Coordinates(latitude: 51.5, longitude: -0.12),
            address: "27 Monmouth St, London",
            cityName: "London",
            countryCode: countryCode,
            placeTypeID: "cafe"
        )
    }

    private func record(
        date: Date = now,
        price: Money = Money(amount: 4.50, currencyCode: "USD"),
        place: Location.Place? = nil
    ) -> Record {
        Record.fixture(
            price: price,
            date: date,
            place: place ?? self.place()
        )
    }

    // MARK: - firstCup

    func test_firstCup_firesWhenHistoryHasOneRecord() {
        let r = record()
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r,
            history: [r],
            firedMilestoneIDs: [],
            clock: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(result, .firstCup)
    }

    // MARK: - cupTotal

    func test_cupTotal_firesOnExactThreshold10() {
        let history = (0..<10).map { i in record(date: Self.date(daysAgo: i)) }
        let r = history.last!
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r,
            history: history,
            firedMilestoneIDs: ["firstCup"], // pre-fired so it doesn't pre-empt
            clock: Self.now,
            calendar: Self.calendar
        )
        // We may also fire "streak:10"... well streak[7] not 10, so 10 isn't a streak threshold.
        // But if 10 records on 10 consecutive days we hit streak:7 too. Priority cupTotal=1 < streak=2.
        XCTAssertEqual(result, .cupTotal(count: 10))
    }

    func test_cupTotal_doesNotFireBetweenThresholds() {
        let history = (0..<11).map { i in record(date: Self.date(daysAgo: i + 100)) }
        let r = history.last!
        // Day-offsets are spaced so no streak fires (each record on a
        // different far-past day, but they are all consecutive — let's
        // bump them apart).
        let spaced = (0..<11).map { i in record(date: Self.date(daysAgo: i * 10 + 100)) }
        let r2 = spaced.last!
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r2,
            history: spaced,
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // 11 records → no cupTotal threshold; record dates are scattered → no streak.
        XCTAssertNil(result)
        _ = r // unused — `spaced` is what we actually evaluate.
    }

    // MARK: - streak

    func test_streak_firesOnSeven_consecutiveDays() {
        // 7 records, one per consecutive day ending today.
        let history = (0..<7).map { i in record(date: Self.date(daysAgo: i)) }
        let r = history[0] // today's record
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r,
            history: history,
            // Pre-fire firstCup, cupTotal so streak isn't pre-empted by them.
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // 7 records on 7 distinct days → streak 7. cupTotal[10] not hit.
        // Priority: streak (2). Should be .streak(7).
        XCTAssertEqual(result, .streak(days: 7))
    }

    func test_streak_doesNotFireWhenGap() {
        // 3 records yesterday, 3 records 5 days ago — not consecutive
        // ending today.
        var history: [Record] = []
        history.append(contentsOf: (0..<3).map { _ in record(date: Self.date(daysAgo: 1)) })
        history.append(contentsOf: (0..<3).map { _ in record(date: Self.date(daysAgo: 5)) })
        let r = record(date: Self.date(daysAgo: 1))
        history.append(r)
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r,
            history: history,
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // Today (0 days ago) has NO record → streak counts back from
        // start-of-today, which has no records → streak 0. Not in
        // thresholds. No other ladder hits either. Should be nil.
        XCTAssertNil(result)
    }

    // MARK: - countryNew

    func test_countryNew_firesOnFirstSaveInNewCountry() {
        let priorPlaces = (0..<5).map { _ in place(id: UUID(), countryCode: "GB") }
        let priorRecords = priorPlaces.map { record(date: Self.date(daysAgo: 30), place: $0) }
        // Now save in France — second distinct country, but ordinal
        // 2 isn't in the threshold ladder [1, 5, 10, 25].
        // We need to test ordinal=1 specifically. So make priors
        // empty-of-country (nil) and then save in GB.
        let priorEmpty = (0..<3).map { _ in
            record(date: Self.date(daysAgo: 30), place: place(countryCode: nil))
        }
        let newCountryPlace = place(countryCode: "GB")
        let newRecord = record(date: Self.now, place: newCountryPlace)
        let history = priorEmpty + [newRecord]
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: newRecord,
            history: history,
            firedMilestoneIDs: ["firstCup", "cupTotal:10"], // suppress those
            clock: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(result, .countryNew(code: "GB", total: 1))
        _ = priorPlaces
        _ = priorRecords
    }

    func test_countryNew_doesNotFireForRepeatedCountry() {
        let p1 = place(countryCode: "GB")
        let p2 = place(countryCode: "GB")
        let r1 = record(date: Self.date(daysAgo: 5), place: p1)
        let r2 = record(date: Self.now, place: p2)
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r2,
            history: [r1, r2],
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // Same country — no countryNew. No other ladder hit
        // (2 records, no streak: r1 5 days ago, r2 today, gap → streak 1).
        XCTAssertNil(result)
    }

    // MARK: - placeNew

    func test_placeNew_firesOnFirstSaveAtNewPlace() {
        // Place ordinal 1 IS in the ladder.
        let newPlace = place(name: "Best Cafe", countryCode: nil) // nil to suppress country
        let newRecord = record(date: Self.now, place: newPlace)
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: newRecord,
            history: [newRecord],
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // history.count == 1 → firstCup fires too, but pre-fired.
        // place ordinal 1 → placeNew. No country (nil). No currency
        // milestone (1st USD save → currencyNew(USD, 1) also fires).
        // Priority: placeNew=4 < currencyNew=5. Should be placeNew.
        XCTAssertEqual(result, .placeNew(name: "Best Cafe", total: 1))
    }

    // MARK: - currencyNew

    func test_currencyNew_firesOnFirstDistinctCurrency() {
        // Pre-create 2 records in USD (ordinal currency=1 already used).
        let usdHistory = (0..<2).map { _ in
            record(
                date: Self.date(daysAgo: 30),
                price: Money(amount: 5, currencyCode: "USD"),
                place: place(countryCode: "US")
            )
        }
        // Now log in JPY — distinct currency, ordinal 2. Not in
        // [1, 3, 5, 10] → no currency milestone. Need ordinal 3 for fire.
        let eurRecord = record(
            date: Self.date(daysAgo: 1),
            price: Money(amount: 5, currencyCode: "EUR"),
            place: place(countryCode: "FR")
        )
        let jpyRecord = record(
            date: Self.now,
            price: Money(amount: 500, currencyCode: "JPY"),
            place: place(countryCode: "JP")
        )
        let history = usdHistory + [eurRecord, jpyRecord]
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: jpyRecord,
            history: history,
            // Suppress firstCup, cupTotal (4 records — none in ladder), country (JP not in [1,5,10,25] since ordinal=3).
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // JPY = 3rd distinct currency, ordinal in [1, 3, 5, 10]. ✓
        // place ordinal: priors had 2 places; new = 3rd → not in [1,10,50] → no.
        // country ordinal: 3rd → not in [1,5,10,25] → no.
        // streak: jpy today, eur yesterday, usd 30d ago → streak 2 (today + yesterday). Not in [7,14...]. No.
        // → currencyNew(JPY, 3) wins.
        XCTAssertEqual(result, .currencyNew(code: "JPY", total: 3))
    }

    // MARK: - expensive

    func test_expensive_firesAtTwiceMedian_withSampleAtLeast10() {
        // 11 prior records all priced at 5 USD → median 5. New
        // record priced 12 → 12 ≥ 10 → fires.
        let priorPlace = place(name: "Same Cafe", countryCode: nil)
        let priors = (0..<11).map { _ in
            record(
                date: Self.date(daysAgo: 200),
                price: Money(amount: 5, currencyCode: "USD"),
                place: priorPlace
            )
        }
        let new = record(
            date: Self.now,
            price: Money(amount: 12, currencyCode: "USD"),
            place: priorPlace
        )
        let history = priors + [new]
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: new,
            history: history,
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // 12 records — no cupTotal hit (10 in ladder, but 12 is current count, not in ladder).
        // Same place → no placeNew. No country (nil). Same currency. Streak: only 1 day (today).
        // → expensive should win.
        guard case .expensive(let r, let factor) = result else {
            XCTFail("Expected .expensive, got \(String(describing: result))")
            return
        }
        XCTAssertEqual(r.id, new.id)
        XCTAssertEqual(factor, 2.0)
    }

    func test_expensive_doesNotFireBelowMinSampleSize() {
        // 5 prior records (under sample threshold 10).
        let priors = (0..<5).map { _ in
            record(
                date: Self.date(daysAgo: 200),
                price: Money(amount: 5, currencyCode: "USD"),
                place: place(countryCode: nil)
            )
        }
        let new = record(
            date: Self.now,
            price: Money(amount: 999, currencyCode: "USD"),
            place: place(countryCode: nil)
        )
        let history = priors + [new]
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: new,
            history: history,
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // 6 records — no cupTotal. Different places (random UUIDs) → placeNew(6)? Not in [1,10,50] → no.
        // Same currency (USD) → not novel, no currencyNew.
        // No streak (only today).
        // Sample < 10 → no expensive.
        // → nil.
        XCTAssertNil(result)
    }

    // MARK: - Priority

    func test_priority_cupTotalBeatsCountry_onSameSave() {
        // Construct a save that hits BOTH cupTotal[10] and
        // countryNew(ordinal 1). cupTotal priority 1 < countryNew 3.
        var history: [Record] = []
        // 9 priors in nil-country.
        for i in 0..<9 {
            history.append(record(
                date: Self.date(daysAgo: i + 50),
                place: place(countryCode: nil)
            ))
        }
        // 10th record introduces GB.
        let new = record(
            date: Self.now,
            place: place(countryCode: "GB")
        )
        history.append(new)
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: new,
            history: history,
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(result, .cupTotal(count: 10))
    }

    // MARK: - firedMilestoneIDs filter

    func test_firedFilter_excludesAlreadyCelebrated() {
        let r = record()
        // Pre-fire firstCup + countryNew + placeNew. Only currencyNew
        // remains in candidates (ordinal 1 USD).
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r,
            history: [r],
            firedMilestoneIDs: ["firstCup", "country:1", "place:1"],
            clock: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(result, .currencyNew(code: "USD", total: 1))
    }

    func test_firedFilter_returnsCountryNewWhenItIsTheOnlyUnfiredCandidate() {
        // Same setup but only `country:1` not pre-fired — the test
        // asserts the priority order: countryNew (3) wins over
        // placeNew (4) and currencyNew (5).
        let r = record()
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r,
            history: [r],
            firedMilestoneIDs: ["firstCup"],
            clock: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(result, .countryNew(code: "GB", total: 1))
    }

    // MARK: - Graceful nil-country / nil-place handling

    func test_nilCountry_doesNotCrashOrFireCountryMilestone() {
        let p = place(countryCode: nil)
        let r = record(place: p)
        let result = SaveMilestoneEvaluator.evaluate(
            newRecord: r,
            history: [r],
            firedMilestoneIDs: ["firstCup", "place:1", "currency:1"],
            clock: Self.now,
            calendar: Self.calendar
        )
        // No country → no countryNew. firstCup, place:1, currency:1 pre-fired. No other.
        XCTAssertNil(result)
    }

    // MARK: - Stable IDs

    func test_stableIDs_areDeterministic() {
        XCTAssertEqual(SaveMilestone.firstCup.stableID(calendar: Self.calendar), "firstCup")
        XCTAssertEqual(
            SaveMilestone.cupTotal(count: 100).stableID(calendar: Self.calendar),
            "cupTotal:100"
        )
        XCTAssertEqual(
            SaveMilestone.streak(days: 30).stableID(calendar: Self.calendar),
            "streak:30"
        )
        XCTAssertEqual(
            SaveMilestone.countryNew(code: "RU", total: 5).stableID(calendar: Self.calendar),
            "country:5"
        )
        XCTAssertEqual(
            SaveMilestone.placeNew(name: "X", total: 10).stableID(calendar: Self.calendar),
            "place:10"
        )
        XCTAssertEqual(
            SaveMilestone.currencyNew(code: "JPY", total: 3).stableID(calendar: Self.calendar),
            "currency:3"
        )
        let expensiveRecord = record(
            date: Date(timeIntervalSince1970: 1_780_660_800), // 2026-06-01
            price: Money(amount: 20, currencyCode: "USD")
        )
        XCTAssertEqual(
            SaveMilestone.expensive(record: expensiveRecord, factor: 2.0).stableID(calendar: Self.calendar),
            "expensive:2026-06"
        )
    }
}

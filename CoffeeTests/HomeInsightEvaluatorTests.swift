import XCTest
@testable import Coffee

/// C67 — pure-core unit tests for `HomeInsightEvaluator`.
///
/// Mirrors the style of `AchievementEvaluatorTests`: pinned `now`,
/// UTC `gregorian` calendar, focused per-kind helpers. Each rule is
/// exercised with both happy-path and boundary cases so changes to
/// the tunable constants surface in CI as failing tests, not silent
/// behavioural drift.
final class HomeInsightEvaluatorTests: XCTestCase {

    // MARK: - Reference clock & calendar

    /// 2026-05-15T12:00:00Z — same anchor as `AchievementEvaluatorTests`
    /// so multi-engine tests can share fixtures without time skew.
    private static let now = Date(timeIntervalSince1970: 1_779_192_000)

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    // MARK: - Helpers

    private func profile(baseCurrency: String = "USD") -> UserProfile {
        let created = date(daysAgo: 365)
        return UserProfile(
            userID: "test-user",
            firstName: "Test",
            lastName: nil,
            countryCode: "GB",
            baseCurrencyCode: baseCurrency,
            avatarURL: nil,
            privacyAcceptedAt: created,
            createdAt: created,
            updatedAt: created
        )
    }

    private func record(
        drink: String = "americano",
        date: Date,
        price: Money = Money(amount: 1, currencyCode: "USD"),
        rating: Int? = nil,
        place: Location.Place = .fixture
    ) -> Record {
        Record.fixture(
            drinkTypeID: drink,
            price: price,
            date: date,
            place: place,
            rating: rating
        )
    }

    private func date(daysAgo days: Int, hour: Int = 12) -> Date {
        let dayStart = Self.calendar.date(byAdding: .day, value: -days, to: Self.now)!
        return Self.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: dayStart)!
    }

    /// Cities merge by distance (C132), so each name sits at its own point.
    private static let cityPoints: [String: Location.Coordinates] = [
        "moscow": Location.Coordinates(latitude: 55.75, longitude: 37.62),
        "london": Location.Coordinates(latitude: 51.51, longitude: -0.13),
        "paris": Location.Coordinates(latitude: 48.86, longitude: 2.35),
        "berlin": Location.Coordinates(latitude: 52.52, longitude: 13.40),
        "tokyo": Location.Coordinates(latitude: 35.68, longitude: 139.69)
    ]

    private func place(city: String?, country: String? = "GB", placeType: String = "cafe") -> Location.Place {
        Location.Place(
            coordinates: city.flatMap { Self.cityPoints[$0.lowercased()] }
                ?? Location.Coordinates(latitude: 0, longitude: 0),
            address: "Test \(city ?? "nowhere") \(UUID().uuidString)",
            cityName: city,
            countryCode: country,
            placeTypeID: placeType
        )
    }

    private func snapshotEURBase() -> FXSnapshot {
        FXSnapshot(
            date: Self.now,
            base: "EUR",
            fetchedAt: Self.now,
            source: "test",
            rates: [
                "USD": Decimal(string: "1.10")!,
                "JPY": Decimal(string: "165.00")!,
                "GBP": Decimal(string: "0.85")!
            ]
        )
    }

    /// Convenience runner — pins now/calendar so tests stay terse.
    private func evaluate(
        _ records: [Record],
        profile: UserProfile? = nil,
        fxSnapshot: FXSnapshot? = nil
    ) -> [HomeInsight] {
        HomeInsightEvaluator.evaluate(
            records: records,
            profile: profile ?? self.profile(),
            fxSnapshot: fxSnapshot,
            now: Self.now,
            calendar: Self.calendar
        )
    }

    // MARK: - Empty

    func test_evaluate_emptyRecords_returnsEmpty() {
        let result = evaluate([])
        XCTAssertTrue(result.isEmpty)
    }

    // MARK: - Lifetime

    func test_lifetime_singleRecord_unlocked() {
        let result = evaluate([
            record(date: date(daysAgo: 1), price: Money(amount: Decimal(string: "3.50")!, currencyCode: "USD"))
        ])
        guard case let .lifetime(cups, total, unconverted, _) = result.first(where: { $0.kind == .lifetime }) else {
            return XCTFail("lifetime not produced")
        }
        XCTAssertEqual(cups, 1)
        XCTAssertEqual(total.amount, Decimal(string: "3.50"))
        XCTAssertEqual(total.currencyCode, "USD")
        XCTAssertEqual(unconverted, 0)
    }

    func test_lifetime_mixedCurrenciesWithFX_convertsAndCounts() {
        // base USD, EUR base snapshot has USD rate 1.10.
        // 1 record @ 5.50 USD (already USD, kept as-is)
        // 1 record @ 1.00 EUR (converts to: 1.00 * 1.10 / 1.00 = $1.10)
        let result = evaluate(
            [
                record(date: date(daysAgo: 1), price: Money(amount: Decimal(string: "5.50")!, currencyCode: "USD")),
                record(date: date(daysAgo: 2), price: Money(amount: 1, currencyCode: "EUR"))
            ],
            fxSnapshot: snapshotEURBase()
        )
        guard case let .lifetime(cups, total, unconverted, _) = result.first(where: { $0.kind == .lifetime }) else {
            return XCTFail("lifetime not produced")
        }
        XCTAssertEqual(cups, 2)
        XCTAssertEqual(unconverted, 0)
        XCTAssertEqual(total.currencyCode, "USD")
        XCTAssertEqual(total.amount, Decimal(string: "6.60"))
    }

    func test_lifetime_unconvertibleRecords_countedSeparately() {
        // No FX snapshot — only USD records (base) convert cleanly.
        let result = evaluate(
            [
                record(date: date(daysAgo: 1), price: Money(amount: 3, currencyCode: "USD")),
                record(date: date(daysAgo: 2), price: Money(amount: 5, currencyCode: "EUR")),
                record(date: date(daysAgo: 3), price: Money(amount: 500, currencyCode: "JPY"))
            ],
            fxSnapshot: nil
        )
        guard case let .lifetime(cups, total, unconverted, _) = result.first(where: { $0.kind == .lifetime }) else {
            return XCTFail("lifetime not produced")
        }
        XCTAssertEqual(cups, 3)
        XCTAssertEqual(unconverted, 2)
        XCTAssertEqual(total.amount, Decimal(3))
    }

    // MARK: - Lifetime sparkline window (C72 polish v1)

    func test_lifetime_sparklineWindow_longHistory_isMonthlyWithPeakIndex() {
        // History span > 90 days → monthly mode. 3 records this month
        // + 1 record one month ago + 1 record five months ago. Peak =
        // current month (3 cups, last index).
        var records: [Record] = [
            record(date: date(daysAgo: 0)),
            record(date: date(daysAgo: 1)),
            record(date: date(daysAgo: 2))
        ]
        let oneMonthAgo = Self.calendar.date(byAdding: .month, value: -1, to: Self.now)!
        records.append(record(date: oneMonthAgo))
        let fiveMonthsAgo = Self.calendar.date(byAdding: .month, value: -5, to: Self.now)!
        records.append(record(date: fiveMonthsAgo))

        let result = evaluate(records)
        guard case let .lifetime(_, _, _, window) =
                result.first(where: { $0.kind == .lifetime }) else {
            return XCTFail("lifetime not produced")
        }
        guard case let .monthly(cupsByMonth, peakIndex, peakDate, avg) = window else {
            return XCTFail("expected .monthly window for >90d history, got \(window)")
        }
        XCTAssertEqual(cupsByMonth.count, 12)
        XCTAssertEqual(cupsByMonth.last, 3, "current month (last element) carries 3 records")
        XCTAssertEqual(cupsByMonth[cupsByMonth.count - 2], 1, "one month ago carries 1 record")
        XCTAssertEqual(cupsByMonth[cupsByMonth.count - 6], 1, "five months ago carries 1 record")
        XCTAssertEqual(peakIndex, cupsByMonth.count - 1, "peak is current month (3 cups)")
        // 3 active months (3, 1, 1) → avg = 5/3 ≈ 1.666…
        XCTAssertEqual(avg, 5.0 / 3.0, accuracy: 0.0001)
        // peakDate should be the start of the current calendar month.
        let currentMonthStart = Self.calendar.dateInterval(of: .month, for: Self.now)!.start
        XCTAssertEqual(peakDate, currentMonthStart)
    }

    func test_lifetime_sparklineWindow_recordsOlderThanWindow_excluded() {
        // 1 record this month + 1 record 14 months ago (outside the
        // 12-month window) → only the current month is counted, and
        // the 14-month span pushes us into monthly mode.
        let result = evaluate([
            record(date: date(daysAgo: 0)),
            record(date: Self.calendar.date(byAdding: .month, value: -14, to: Self.now)!)
        ])
        guard case let .lifetime(_, _, _, window) =
                result.first(where: { $0.kind == .lifetime }) else {
            return XCTFail("lifetime not produced")
        }
        guard case let .monthly(cupsByMonth, _, _, _) = window else {
            return XCTFail("expected .monthly window for >90d span, got \(window)")
        }
        XCTAssertEqual(cupsByMonth.count, 12)
        XCTAssertEqual(cupsByMonth.reduce(0, +), 1, "only the current-month record falls in the window")
    }

    func test_lifetime_sparklineWindow_shortHistory_isDailyWith30Elements() {
        // All records inside the 90-day cutover → daily mode.
        // 2 today + 1 yesterday + 1 ten days ago.
        let records = [
            record(date: date(daysAgo: 0)),
            record(date: date(daysAgo: 0)),
            record(date: date(daysAgo: 1)),
            record(date: date(daysAgo: 10))
        ]
        let result = evaluate(records)
        guard case let .lifetime(_, _, _, window) =
                result.first(where: { $0.kind == .lifetime }) else {
            return XCTFail("lifetime not produced")
        }
        guard case let .daily(cupsPerDay) = window else {
            return XCTFail("expected .daily window for <90d history, got \(window)")
        }
        XCTAssertEqual(cupsPerDay.count, 30, "daily window length pinned at 30")
        XCTAssertEqual(cupsPerDay.last, 2, "today (last element) carries 2 records")
        XCTAssertEqual(cupsPerDay[cupsPerDay.count - 2], 1, "yesterday carries 1 record")
        XCTAssertEqual(cupsPerDay[cupsPerDay.count - 11], 1, "10 days ago carries 1 record")
    }

    func test_lifetime_sparklineWindow_peakTiebreak_picksLatestMonth() {
        // Two months with equal peak counts (1 cup each): 2 months ago
        // and current month. Latest-month tiebreak → peakIndex points
        // to the current month (last index).
        let records = [
            record(date: date(daysAgo: 0)),
            record(date: Self.calendar.date(byAdding: .month, value: -2, to: Self.now)!),
            // Force >90d span so we land in .monthly mode.
            record(date: Self.calendar.date(byAdding: .month, value: -5, to: Self.now)!)
        ]
        let result = evaluate(records)
        guard case let .lifetime(_, _, _, .monthly(cupsByMonth, peakIndex, _, _)) =
                result.first(where: { $0.kind == .lifetime }) else {
            return XCTFail("expected monthly lifetime payload")
        }
        XCTAssertEqual(peakIndex, cupsByMonth.count - 1, "tiebreak picks the latest month")
    }

    // MARK: - Favourite drink

    func test_favouriteDrink_clearWinner_unlockedWithRunnerUp() {
        // 5+ records → meets threshold. 3 cappuccino + 2 americano.
        var records: [Record] = []
        for index in 0..<3 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 10 - index)))
        }
        for index in 0..<2 {
            records.append(record(drink: "americano", date: date(daysAgo: 7 - index)))
        }
        let result = evaluate(records)
        guard case let .favouriteDrink(id, count, totalCups, runnerUpID, runnerUpCount, _) =
                result.first(where: { $0.kind == .favouriteDrink }) else {
            return XCTFail("favouriteDrink not produced")
        }
        XCTAssertEqual(id, "cappuccino")
        XCTAssertEqual(count, 3)
        XCTAssertEqual(totalCups, 5)
        XCTAssertEqual(runnerUpID, "americano")
        XCTAssertEqual(runnerUpCount, 2)
    }

    func test_favouriteDrink_underThreshold_skipped() {
        // 4 records — under min 5.
        let result = evaluate((0..<4).map { record(drink: "cappuccino", date: date(daysAgo: $0)) })
        XCTAssertFalse(result.contains(where: { $0.kind == .favouriteDrink }))
    }

    func test_favouriteDrink_tieByCount_picksMostRecent() {
        // 3 cappuccino @ 10..8 days ago + 3 americano @ 7..5 days ago.
        // Both have 3; americano is more recent → wins.
        var records: [Record] = []
        for index in 0..<3 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 10 - index)))
        }
        for index in 0..<3 {
            records.append(record(drink: "americano", date: date(daysAgo: 7 - index)))
        }
        let result = evaluate(records)
        guard case let .favouriteDrink(id, _, _, runnerUpID, _, _) =
                result.first(where: { $0.kind == .favouriteDrink }) else {
            return XCTFail("favouriteDrink not produced")
        }
        XCTAssertEqual(id, "americano")
        XCTAssertEqual(runnerUpID, "cappuccino")
    }

    // MARK: - Favourite city

    func test_favouriteCity_caseInsensitiveCounting() {
        // "Moscow" and "moscow" should fold into one city.
        let records = [
            record(date: date(daysAgo: 5), place: place(city: "Moscow")),
            record(date: date(daysAgo: 4), place: place(city: "moscow")),
            record(date: date(daysAgo: 3), place: place(city: "Moscow")),
            record(date: date(daysAgo: 2), place: place(city: "London")),
            record(date: date(daysAgo: 1), place: place(city: "London"))
        ]
        let result = evaluate(records)
        guard case let .favouriteCity(cityName, _, count, total, _, _, _) =
                result.first(where: { $0.kind == .favouriteCity }) else {
            return XCTFail("favouriteCity not produced")
        }
        XCTAssertEqual(cityName, "Moscow")  // most used spelling
        XCTAssertEqual(count, 3)
        XCTAssertEqual(total, 5)
    }

    func test_favouriteCity_underThreshold_skipped() {
        let result = evaluate((0..<4).map {
            record(date: date(daysAgo: $0), place: place(city: "London"))
        })
        XCTAssertFalse(result.contains(where: { $0.kind == .favouriteCity }))
    }

    func test_favouriteCity_nilCitiesSkipped() {
        // 5 records but only 2 with cityName → city counts 2; the
        // remaining 3 are skipped from the bucket, but minThreshold
        // is by total records (still 5). Top city = Paris (2).
        let records = [
            record(date: date(daysAgo: 5), place: place(city: nil)),
            record(date: date(daysAgo: 4), place: place(city: nil)),
            record(date: date(daysAgo: 3), place: place(city: nil)),
            record(date: date(daysAgo: 2), place: place(city: "Paris")),
            record(date: date(daysAgo: 1), place: place(city: "Paris"))
        ]
        let result = evaluate(records)
        guard case let .favouriteCity(cityName, _, count, _, _, _, _) =
                result.first(where: { $0.kind == .favouriteCity }) else {
            return XCTFail("favouriteCity not produced")
        }
        XCTAssertEqual(cityName, "Paris")
        XCTAssertEqual(count, 2)
    }

    // MARK: - Favourite place type

    func test_favouritePlaceType_picksTopByCount() {
        let records: [Record] = [
            record(date: date(daysAgo: 5), place: place(city: "London", placeType: "cafe")),
            record(date: date(daysAgo: 4), place: place(city: "London", placeType: "cafe")),
            record(date: date(daysAgo: 3), place: place(city: "London", placeType: "cafe")),
            record(date: date(daysAgo: 2), place: place(city: "London", placeType: "home")),
            record(date: date(daysAgo: 1), place: place(city: "London", placeType: "office"))
        ]
        let result = evaluate(records)
        guard case let .favouritePlaceType(id, count, _, _, _, _) =
                result.first(where: { $0.kind == .favouritePlaceType }) else {
            return XCTFail("favouritePlaceType not produced")
        }
        XCTAssertEqual(id, "cafe")
        XCTAssertEqual(count, 3)
    }

    // MARK: - Current streak

    func test_currentStreak_endingToday_active() {
        // Records on day 0, 1, 2 ago.
        let records = (0..<3).map { record(date: date(daysAgo: $0)) }
        let result = evaluate(records)
        guard case let .currentStreak(active, longest, _) =
                result.first(where: { $0.kind == .currentStreak }) else {
            return XCTFail("currentStreak not produced")
        }
        XCTAssertEqual(active, 3)
        XCTAssertEqual(longest, 3)
    }

    func test_currentStreak_endingYesterday_stillActive() {
        // Records 1, 2, 3 days ago — last is yesterday, still in window.
        let records = (1...3).map { record(date: date(daysAgo: $0)) }
        let result = evaluate(records)
        guard case let .currentStreak(active, _, _) =
                result.first(where: { $0.kind == .currentStreak }) else {
            return XCTFail("currentStreak not produced")
        }
        XCTAssertEqual(active, 3)
    }

    func test_currentStreak_lastLogTwoDaysAgo_inactive() {
        let records = (2...4).map { record(date: date(daysAgo: $0)) }
        let result = evaluate(records)
        XCTAssertFalse(result.contains(where: { $0.kind == .currentStreak }))
    }

    func test_currentStreak_longestEverHigherThanActive() {
        // A 5-day run a month ago + a 2-day active run now → longest 5.
        var records: [Record] = []
        for offset in 0..<5 {
            records.append(record(date: date(daysAgo: 30 - offset)))
        }
        records.append(record(date: date(daysAgo: 0)))
        records.append(record(date: date(daysAgo: 1)))
        let result = evaluate(records)
        guard case let .currentStreak(active, longest, _) =
                result.first(where: { $0.kind == .currentStreak }) else {
            return XCTFail("currentStreak not produced")
        }
        XCTAssertEqual(active, 2)
        XCTAssertEqual(longest, 5)
    }

    // MARK: - Current streak daily viz payload (C72)

    func test_currentStreak_cupsByDayLast14_oldestToNewest_bucketsCorrectDays() {
        // Active 3-day run ending today (days 0, 1, 2).
        // Window is 14 days, output length must be 14.
        // Last 3 elements should be [1, 1, 1] (oldest→newest), the
        // earlier 11 elements should be 0.
        let records = (0..<3).map { record(date: date(daysAgo: $0)) }
        let result = evaluate(records)
        guard case let .currentStreak(_, _, cupsByDay) =
                result.first(where: { $0.kind == .currentStreak }) else {
            return XCTFail("currentStreak not produced")
        }
        XCTAssertEqual(cupsByDay.count, 14)
        XCTAssertEqual(cupsByDay.suffix(3), [1, 1, 1])
        XCTAssertEqual(cupsByDay.prefix(11).reduce(0, +), 0, "older days zero")
    }

    func test_currentStreak_cupsByDayLast14_collapsesMultipleSameDayRecords() {
        // 3 records today + 1 yesterday → today bucket = 3, yesterday = 1.
        var records: [Record] = (0..<3).map { _ in record(date: date(daysAgo: 0, hour: 9)) }
        records.append(record(date: date(daysAgo: 1, hour: 9)))
        // Need active streak (≥ 2 days, last is today/yesterday) — already met.
        let result = evaluate(records)
        guard case let .currentStreak(_, _, cupsByDay) =
                result.first(where: { $0.kind == .currentStreak }) else {
            return XCTFail("currentStreak not produced")
        }
        XCTAssertEqual(cupsByDay.last, 3, "today bucket holds 3 cups")
        XCTAssertEqual(cupsByDay[cupsByDay.count - 2], 1, "yesterday bucket holds 1 cup")
    }

    // MARK: - Biggest spend

    func test_biggestSpend_singleCurrency_picksMax() {
        let records: [Record] = [
            record(date: date(daysAgo: 3), price: Money(amount: 3, currencyCode: "USD")),
            record(date: date(daysAgo: 2), price: Money(amount: 7, currencyCode: "USD")),
            record(date: date(daysAgo: 1), price: Money(amount: 5, currencyCode: "USD"))
        ]
        let result = evaluate(records)
        guard case let .biggestSpend(original, converted, _, _, _, topSpends) =
                result.first(where: { $0.kind == .biggestSpend }) else {
            return XCTFail("biggestSpend not produced")
        }
        XCTAssertEqual(original.amount, Decimal(7))
        XCTAssertEqual(converted.amount, Decimal(7))
        XCTAssertEqual(converted.currencyCode, "USD")
        XCTAssertEqual(topSpends.count, 3)
        XCTAssertEqual(topSpends.first?.convertedPrice.amount, Decimal(7))
    }

    func test_biggestSpend_crossCurrencyWithFX_normalizesAndPicks() {
        // base USD. 5 USD vs 5 EUR vs 500 JPY:
        //   USD 5 → $5 (identity)
        //   EUR 5 → 5 * 1.10 = $5.50  (rate USD=1.10 EUR=1 implied)
        //   JPY 500 → 500 * 1.10/165 = $3.33...
        // → EUR 5 wins.
        let records: [Record] = [
            record(date: date(daysAgo: 3), price: Money(amount: 5, currencyCode: "USD"), place: place(city: "NYC", country: "US")),
            record(date: date(daysAgo: 2), price: Money(amount: 5, currencyCode: "EUR"), place: place(city: "Berlin", country: "DE")),
            record(date: date(daysAgo: 1), price: Money(amount: 500, currencyCode: "JPY"), place: place(city: "Tokyo", country: "JP"))
        ]
        let result = evaluate(records, fxSnapshot: snapshotEURBase())
        guard case let .biggestSpend(original, converted, _, city, _, topSpends) =
                result.first(where: { $0.kind == .biggestSpend }) else {
            return XCTFail("biggestSpend not produced")
        }
        XCTAssertEqual(original.amount, Decimal(5))
        XCTAssertEqual(original.currencyCode, "EUR")
        XCTAssertEqual(converted.amount, Decimal(string: "5.50"))
        XCTAssertEqual(city, "Berlin")
        XCTAssertEqual(topSpends.count, 3)
        XCTAssertEqual(topSpends.first?.convertedPrice.currencyCode, "USD")
    }

    func test_biggestSpend_topSpends_sortedDescending() {
        let records: [Record] = (1...6).map { index in
            record(
                date: date(daysAgo: index),
                price: Money(amount: Decimal(index), currencyCode: "USD")
            )
        }
        let result = evaluate(records)
        guard case let .biggestSpend(_, _, _, _, _, topSpends) =
                result.first(where: { $0.kind == .biggestSpend }) else {
            return XCTFail("biggestSpend not produced")
        }
        XCTAssertEqual(topSpends.count, 3)
        XCTAssertEqual(
            topSpends.map(\.convertedPrice.amount),
            [Decimal(6), Decimal(5), Decimal(4)]
        )
    }

    func test_biggestSpend_foreignCurrencyNoFX_skipped() {
        // base USD, no FX, all EUR/JPY records → no biggestSpend.
        let records: [Record] = [
            record(date: date(daysAgo: 3), price: Money(amount: 5, currencyCode: "EUR")),
            record(date: date(daysAgo: 2), price: Money(amount: 5, currencyCode: "EUR")),
            record(date: date(daysAgo: 1), price: Money(amount: 500, currencyCode: "JPY"))
        ]
        let result = evaluate(records, fxSnapshot: nil)
        XCTAssertFalse(result.contains(where: { $0.kind == .biggestSpend }))
    }

    // MARK: - Best rated drink

    func test_bestRatedDrink_underTotalThreshold_skipped() {
        // Only 9 records — below the catalog min of 10.
        let records = (0..<9).map {
            record(drink: "cappuccino", date: date(daysAgo: $0), rating: 5)
        }
        let result = evaluate(records)
        XCTAssertFalse(result.contains(where: { $0.kind == .bestRatedDrink }))
    }

    func test_bestRatedDrink_meetsAllThresholds_picksHighest() {
        // 10 cappuccino @ 4 stars + 3 espresso @ 5 stars (all rated).
        // Total = 13 records (≥10), espresso has 3 rated (≥3 per-drink
        // threshold), avg 5.0 > cappuccino 4.0 → espresso wins.
        var records: [Record] = []
        for index in 0..<10 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 30 - index), rating: 4))
        }
        for index in 0..<3 {
            records.append(record(drink: "espresso", date: date(daysAgo: 20 - index), rating: 5))
        }
        let result = evaluate(records)
        guard case let .bestRatedDrink(id, avg, count, ratingCounts) =
                result.first(where: { $0.kind == .bestRatedDrink }) else {
            return XCTFail("bestRatedDrink not produced")
        }
        XCTAssertEqual(id, "espresso")
        XCTAssertEqual(avg, 5.0, accuracy: 0.001)
        XCTAssertEqual(count, 3)
        XCTAssertEqual(ratingCounts, [0, 0, 0, 0, 3])
    }

    func test_bestRatedDrink_drinkUnderPerDrinkThreshold_skipped() {
        // 10 cappuccino @ 4 stars + 2 espresso @ 5 stars (under per-drink
        // threshold 3). espresso must NOT win even though avg is higher.
        var records: [Record] = []
        for index in 0..<10 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 30 - index), rating: 4))
        }
        for index in 0..<2 {
            records.append(record(drink: "espresso", date: date(daysAgo: 20 - index), rating: 5))
        }
        let result = evaluate(records)
        guard case let .bestRatedDrink(id, avg, _, ratingCounts) =
                result.first(where: { $0.kind == .bestRatedDrink }) else {
            return XCTFail("bestRatedDrink not produced")
        }
        XCTAssertEqual(id, "cappuccino")
        XCTAssertEqual(avg, 4.0, accuracy: 0.001)
        XCTAssertEqual(ratingCounts, [0, 0, 0, 10, 0])
    }

    func test_favouriteCity_carriesRunnerUp() {
        let records: [Record] = [
            record(date: date(daysAgo: 1), place: place(city: "Moscow")),
            record(date: date(daysAgo: 2), place: place(city: "Moscow")),
            record(date: date(daysAgo: 3), place: place(city: "Moscow")),
            record(date: date(daysAgo: 4), place: place(city: "Berlin")),
            record(date: date(daysAgo: 5), place: place(city: "Berlin"))
        ]
        let result = evaluate(records)
        guard case let .favouriteCity(city, _, count, total, runnerUp, runnerUpCount, otherDistinct) =
                result.first(where: { $0.kind == .favouriteCity }) else {
            return XCTFail("favouriteCity not produced")
        }
        XCTAssertEqual(city, "Moscow")
        XCTAssertEqual(count, 3)
        XCTAssertEqual(total, 5)
        XCTAssertEqual(runnerUp, "Berlin")
        XCTAssertEqual(runnerUpCount, 2)
        XCTAssertEqual(otherDistinct, 0)
    }

    func test_favouriteCity_otherDistinctCityCount() {
        var records: [Record] = []
        for index in 0..<3 {
            records.append(record(date: date(daysAgo: index), place: place(city: "Moscow")))
        }
        for index in 0..<2 {
            records.append(record(date: date(daysAgo: 10 + index), place: place(city: "Berlin")))
        }
        records.append(record(date: date(daysAgo: 20), place: place(city: "Paris")))
        records.append(record(date: date(daysAgo: 21), place: place(city: "Tokyo")))
        records.append(record(date: date(daysAgo: 22), place: place(city: "London")))

        let result = evaluate(records)
        guard case let .favouriteCity(_, _, _, _, _, _, otherDistinct) =
                result.first(where: { $0.kind == .favouriteCity }) else {
            return XCTFail("favouriteCity not produced")
        }
        XCTAssertEqual(otherDistinct, 3)
    }

    // MARK: - Time of day pattern

    func test_timeOfDay_morningDominant_produced() {
        // 8 morning (hour 8) + 2 evening (hour 18). Total 10.
        // morning share = 0.80 > 0.50 → produced.
        var records: [Record] = []
        for index in 0..<8 {
            records.append(record(date: date(daysAgo: 30 - index, hour: 8)))
        }
        for index in 0..<2 {
            records.append(record(date: date(daysAgo: 22 - index, hour: 18)))
        }
        let result = evaluate(records)
        guard case let .timeOfDayPattern(bucket, share, bucketCounts, total) =
                result.first(where: { $0.kind == .timeOfDayPattern }) else {
            return XCTFail("timeOfDayPattern not produced")
        }
        XCTAssertEqual(bucket, .morning)
        XCTAssertEqual(share, 0.8, accuracy: 0.001)
        XCTAssertEqual(bucketCounts[.morning], 8)
        XCTAssertEqual(total, 10)
    }

    func test_timeOfDay_bucketCountsAlwaysCarryAllThreeBuckets() {
        // Even when a bucket has zero records, the dictionary must
        // carry the key (so the C72 histogram view can iterate
        // TimeOfDayBucket.allCases without nil-handling per bar).
        // 11 morning records, 0 afternoon, 0 evening.
        let records = (0..<11).map { record(date: date(daysAgo: 30 - $0, hour: 8)) }
        let result = evaluate(records)
        guard case let .timeOfDayPattern(_, _, bucketCounts, _) =
                result.first(where: { $0.kind == .timeOfDayPattern }) else {
            return XCTFail("timeOfDayPattern not produced")
        }
        XCTAssertEqual(bucketCounts[.morning], 11)
        XCTAssertEqual(bucketCounts[.afternoon], 0, "zero-count bucket still present in payload")
        XCTAssertEqual(bucketCounts[.evening], 0, "zero-count bucket still present in payload")
        XCTAssertEqual(Set(bucketCounts.keys), Set(TimeOfDayBucket.allCases))
    }

    func test_timeOfDay_balanced_skipped() {
        // 4 morning + 4 afternoon + 4 evening → max share 0.333 < 0.5.
        var records: [Record] = []
        for index in 0..<4 {
            records.append(record(date: date(daysAgo: 30 - index, hour: 8)))
        }
        for index in 0..<4 {
            records.append(record(date: date(daysAgo: 26 - index, hour: 14)))
        }
        for index in 0..<4 {
            records.append(record(date: date(daysAgo: 22 - index, hour: 19)))
        }
        let result = evaluate(records)
        XCTAssertFalse(result.contains(where: { $0.kind == .timeOfDayPattern }))
    }

    func test_timeOfDay_exactly50_skipped() {
        // 5 morning + 5 afternoon — share is exactly 0.50, not > 0.50.
        var records: [Record] = []
        for index in 0..<5 {
            records.append(record(date: date(daysAgo: 30 - index, hour: 8)))
        }
        for index in 0..<5 {
            records.append(record(date: date(daysAgo: 25 - index, hour: 14)))
        }
        let result = evaluate(records)
        XCTAssertFalse(result.contains(where: { $0.kind == .timeOfDayPattern }))
    }

    // MARK: - Ordering

    func test_evaluate_ordersByPriorityDesc() {
        // Rich data — many insights produced. Walk the output and
        // assert priorities are monotonically non-increasing.
        var records: [Record] = []
        // 15 cappuccino rated 5 → bestRated + favouriteDrink (count 15)
        for index in 0..<15 {
            records.append(record(
                drink: "cappuccino",
                date: date(daysAgo: 30 - index, hour: 9),
                rating: 5,
                place: place(city: "London", placeType: "cafe")
            ))
        }
        // 3-day active streak → currentStreak
        records.append(record(drink: "americano", date: date(daysAgo: 0, hour: 10)))
        records.append(record(drink: "latte", date: date(daysAgo: 1, hour: 8)))
        records.append(record(drink: "espresso", date: date(daysAgo: 2, hour: 11)))

        let result = evaluate(records)
        for index in 1..<result.count {
            XCTAssertGreaterThanOrEqual(
                result[index - 1].priority, result[index].priority,
                "Insight at \(index - 1) (\(result[index - 1].kind)) should outrank " +
                "insight at \(index) (\(result[index].kind))"
            )
        }
        // Lifetime opens the grid, latestSip closes it.
        XCTAssertEqual(result.first?.kind, .lifetime)
        XCTAssertEqual(result.last?.kind, .latestSip)
    }

    // MARK: - Catalog

    func test_catalog_entriesCoverEveryKind() {
        let catalogKinds = Set(HomeInsightCatalog.entries.map(\.kind))
        let allKinds = Set(HomeInsightKind.allCases)
        XCTAssertEqual(catalogKinds, allKinds)
    }

    func test_catalog_priorityFunctionCoversEveryKind() {
        // priority(for:) returns a deterministic non-negative int for
        // every kind. `.latestSip` is the documented exception at 0
        // (intentional — it renders in its own footer slot and a 0
        // weight guarantees it sorts to the bottom of the deck if
        // ever piped through generic priority-based rendering).
        for kind in HomeInsightKind.allCases {
            let priority = HomeInsightEvaluator.priority(for: kind)
            if kind == .latestSip {
                XCTAssertEqual(
                    priority, 0,
                    "latestSip must stay at priority 0 (footer-only slot)"
                )
            } else {
                XCTAssertGreaterThan(
                    priority, 0,
                    "Kind \(kind) has zero priority — likely missed in the switch"
                )
            }
        }
    }

    func test_catalog_thresholdsMatchEvaluator() {
        // Evaluator reads thresholds from the catalog — verify lookup
        // works for every kind (no kind has nil entry that would
        // collapse to Int.max).
        for kind in HomeInsightKind.allCases {
            XCTAssertLessThan(
                HomeInsightEvaluator.threshold(for: kind),
                Int.max,
                "Kind \(kind) has no catalog entry — threshold lookup falls back to Int.max"
            )
        }
    }

    func test_catalog_lifetimeAlwaysProducedAtOneRecord() {
        // Sanity: catalog says lifetime requires 1, evaluator must honour.
        let result = evaluate([record(date: date(daysAgo: 1))])
        XCTAssertTrue(result.contains(where: { $0.kind == .lifetime }))
    }

    // MARK: - Latest sip (C71)

    func test_latestSip_emptyRecords_notProduced() {
        let result = evaluate([])
        XCTAssertFalse(result.contains(where: { $0.kind == .latestSip }))
    }

    func test_latestSip_singleRecord_unlockedAndCarriesThatRecord() {
        let only = record(date: date(daysAgo: 3))
        let result = evaluate([only])
        guard case let .latestSip(carried) = result.first(where: { $0.kind == .latestSip }) else {
            return XCTFail("latestSip not produced")
        }
        XCTAssertEqual(carried.id, only.id)
    }

    func test_latestSip_picksNewestByDateRegardlessOfInputOrder() {
        // Evaluator must use record.date, not array position — the
        // VM happens to sort newest-first, but pure-core can't rely
        // on that invariant.
        let older = record(date: date(daysAgo: 5))
        let newer = record(date: date(daysAgo: 1))
        let middle = record(date: date(daysAgo: 3))
        let result = evaluate([older, newer, middle])
        guard case let .latestSip(carried) = result.first(where: { $0.kind == .latestSip }) else {
            return XCTFail("latestSip not produced")
        }
        XCTAssertEqual(carried.id, newer.id)
    }

    func test_latestSip_sortedAfterEverythingElseInOutput() {
        // Priority 0 = latestSip should always land at the tail of
        // the evaluator's output, so the view-model rendering loop
        // can rely on `insights.first(where: kind == .latestSip)` to
        // find it without scanning the whole array first.
        let recs = (1...12).map { record(date: date(daysAgo: $0)) }
        let result = evaluate(recs)
        XCTAssertEqual(result.last?.kind, .latestSip)
    }
}

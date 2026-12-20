import XCTest
@testable import Coffee

/// C66 — pure-core unit tests for `AchievementEvaluator`.
///
/// Every test pins `now` and uses a UTC `gregorian` calendar so day /
/// hour bucketing is deterministic in CI. Records and the profile are
/// built with focused helpers that hide the boilerplate fields we
/// don't care about per-test.
final class AchievementEvaluatorTests: XCTestCase {

    // MARK: - Reference clock & calendar

    /// 2026-05-15T12:00:00Z. Far enough from epoch that 30-day windows
    /// can roll comfortably in both directions.
    private static let now = Date(timeIntervalSince1970: 1_779_192_000)

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    // MARK: - Helpers

    private func profile(createdAt: Date) -> UserProfile {
        UserProfile(
            userID: "test-user",
            firstName: "Test",
            lastName: nil,
            countryCode: "GB",
            baseCurrencyCode: "USD",
            avatarURL: nil,
            privacyAcceptedAt: createdAt,
            createdAt: createdAt,
            updatedAt: createdAt
        )
    }

    private func record(
        drink: String = "americano",
        date: Date,
        price: Money = Money(amount: 1, currencyCode: "USD"),
        place: Location.Place = .fixture
    ) -> Record {
        Record.fixture(
            drinkTypeID: drink,
            price: price,
            date: date,
            place: place
        )
    }

    /// Returns `now - days` (UTC calendar).
    private func date(daysAgo days: Int, hour: Int = 12) -> Date {
        let dayStart = Self.calendar.date(
            byAdding: .day, value: -days, to: Self.now
        )!
        return Self.calendar.date(
            bySettingHour: hour, minute: 0, second: 0, of: dayStart
        )!
    }

    /// Place fixture with the given address — used for Explorer tests
    /// where each distinct address bumps the counter.
    private func place(address: String, country: String? = "GB") -> Location.Place {
        Location.Place(
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: address,
            countryCode: country,
            placeTypeID: "cafe"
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
                "RUB": Decimal(string: "100.00")!,
                "GBP": Decimal(string: "0.85")!
            ]
        )
    }

    // MARK: - Newcomer

    func test_newcomer_freshProfile_unlocked() {
        let createdAt = date(daysAgo: 3)
        let result = AchievementEvaluator.evaluate(
            records: [],
            profile: profile(createdAt: createdAt),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(result.map(\.id), [.newcomer])
    }

    func test_newcomer_oldProfile_staysUnlocked() {
        // C112: no 30-day window any more — long-time users keep it.
        let result = AchievementEvaluator.evaluate(
            records: [],
            profile: profile(createdAt: date(daysAgo: 400)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(result.map(\.id), [.newcomer])
    }

    func test_newcomer_profileCreatedSlightlyInTheFuture_stillUnlocked() {
        // Server clock ahead of the device must not lock it at sign-up.
        let result = AchievementEvaluator.evaluate(
            records: [],
            profile: profile(createdAt: Self.now.addingTimeInterval(60)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(result.map(\.id), [.newcomer])
    }

    func test_shouldCelebrate_newcomerOnlyOnTheFirstDay() {
        XCTAssertTrue(AchievementEvaluator.shouldCelebrate(
            .newcomer, profileCreatedAt: Self.now.addingTimeInterval(-3600), now: Self.now
        ))
        XCTAssertFalse(AchievementEvaluator.shouldCelebrate(
            .newcomer, profileCreatedAt: date(daysAgo: 60), now: Self.now
        ))
        XCTAssertTrue(AchievementEvaluator.shouldCelebrate(
            .traveller, profileCreatedAt: date(daysAgo: 60), now: Self.now
        ))
    }

    // MARK: - Drink lover (True to taste, 2026-12-20: one drink 50 times)

    private func evaluate(_ records: [Record]) -> [Achievement] {
        AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 400)),
            now: Self.now,
            calendar: Self.calendar
        )
    }

    func test_drinkLover_fiftyOfOneDrink_unlockedWithParameter() {
        var records = (0..<50).map { record(drink: "cappuccino", date: date(daysAgo: 100 - $0)) }
        records += (0..<30).map { record(drink: "latte", date: date(daysAgo: 300 - $0)) }
        let lover = evaluate(records).first { $0.id == .drinkLover }
        XCTAssertEqual(lover?.parameter, "cappuccino")
    }

    func test_drinkLover_fortyNine_notUnlocked() {
        var records = (0..<49).map { record(drink: "cappuccino", date: date(daysAgo: 100 - $0)) }
        records += (0..<49).map { record(drink: "latte", date: date(daysAgo: 300 - $0)) }
        XCTAssertNil(evaluate(records).first(where: { $0.id == .drinkLover }))
    }

    func test_drinkLover_lateFavourite_stillCounts() {
        // The old rule looked only at the first 20 cups.
        var records = (0..<20).map { record(drink: "drink-\($0)", date: date(daysAgo: 300 - $0)) }
        records += (0..<50).map { record(drink: "latte", date: date(daysAgo: 100 - $0)) }
        XCTAssertEqual(evaluate(records).first(where: { $0.id == .drinkLover })?.parameter, "latte")
    }

    // MARK: - Experimenter (8 drinks)

    func test_experimenter_eightDistinctDrinks_unlocked() {
        let drinks = ["americano", "cappuccino", "latte", "espresso", "mocha", "cortado", "flatWhite", "macchiato"]
        let records = drinks.enumerated().map { record(drink: $1, date: date(daysAgo: 10 - $0)) }
        XCTAssertTrue(evaluate(records).contains(where: { $0.id == .experimenter }))
    }

    func test_experimenter_sevenDistinctDrinks_notUnlocked() {
        let drinks = ["americano", "cappuccino", "latte", "espresso", "mocha", "cortado", "flatWhite"]
        let records = drinks.enumerated().map { record(drink: $1, date: date(daysAgo: 10 - $0)) }
        XCTAssertFalse(evaluate(records).contains(where: { $0.id == .experimenter }))
    }

    // MARK: - Time of day (30 cups each)

    private func cups(_ count: Int, hour: Int) -> [Record] {
        (0..<count).map { record(date: date(daysAgo: 200 - $0, hour: hour)) }
    }

    func test_morning_thirtyCups_unlocked_evenWithMoreOtherCups() {
        let ids = Set(evaluate(cups(30, hour: 8) + cups(100, hour: 15)).map(\.id))
        XCTAssertTrue(ids.contains(.morningPerson))
        XCTAssertTrue(ids.contains(.afternoonPerson))
        XCTAssertFalse(ids.contains(.eveningPerson))
    }

    func test_morning_twentyNine_notUnlocked() {
        XCTAssertFalse(evaluate(cups(29, hour: 8)).contains(where: { $0.id == .morningPerson }))
    }

    func test_timeOfDay_boundaries() {
        XCTAssertTrue(AchievementEvaluator.matchesTimeOfDay(.morningPerson, hour: 5))
        XCTAssertTrue(AchievementEvaluator.matchesTimeOfDay(.morningPerson, hour: 10))
        XCTAssertFalse(AchievementEvaluator.matchesTimeOfDay(.morningPerson, hour: 11))
        XCTAssertFalse(AchievementEvaluator.matchesTimeOfDay(.morningPerson, hour: 4))
        XCTAssertFalse(AchievementEvaluator.matchesTimeOfDay(.afternoonPerson, hour: 12))
        XCTAssertTrue(AchievementEvaluator.matchesTimeOfDay(.afternoonPerson, hour: 13))
        XCTAssertTrue(AchievementEvaluator.matchesTimeOfDay(.afternoonPerson, hour: 17))
        XCTAssertFalse(AchievementEvaluator.matchesTimeOfDay(.afternoonPerson, hour: 18))
        XCTAssertTrue(AchievementEvaluator.matchesTimeOfDay(.eveningPerson, hour: 18))
        XCTAssertTrue(AchievementEvaluator.matchesTimeOfDay(.eveningPerson, hour: 23))
        XCTAssertTrue(AchievementEvaluator.matchesTimeOfDay(.eveningPerson, hour: 2))
        XCTAssertFalse(AchievementEvaluator.matchesTimeOfDay(.eveningPerson, hour: 5))
    }

    func test_evening_lateNightCounts() {
        let ids = Set(evaluate(cups(15, hour: 21) + cups(15, hour: 1)).map(\.id))
        XCTAssertTrue(ids.contains(.eveningPerson))
        XCTAssertFalse(ids.contains(.morningPerson))
    }

    // MARK: - Streak keeper

    func test_streakKeeper_tenConsecutiveDays_unlocked() {
        // Records on 10 consecutive days — should unlock.
        let records = (0..<10).map { index in
            record(date: date(daysAgo: 9 - index, hour: 12))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.contains(where: { $0.id == .streakKeeper }))
    }

    func test_streakKeeper_nineConsecutiveDays_notUnlocked() {
        let records = (0..<9).map { index in
            record(date: date(daysAgo: 8 - index, hour: 12))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .streakKeeper }))
    }

    func test_streakKeeper_brokenByGap_notUnlocked() {
        // 5-day run, 2-day gap, 5-day run — max consecutive = 5.
        var records: [Record] = []
        for offset in [0, 1, 2, 3, 4, 7, 8, 9, 10, 11] {
            records.append(record(date: date(daysAgo: 30 - offset)))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .streakKeeper }))
    }

    func test_streakKeeper_multipleRecordsSameDay_countAsOne() {
        // 9 distinct days, with day 5 having 3 records — still only
        // 9 distinct days, no badge.
        var records: [Record] = []
        for offset in 0..<9 {
            records.append(record(date: date(daysAgo: 10 - offset, hour: 9)))
        }
        records.append(record(date: date(daysAgo: 5, hour: 14)))
        records.append(record(date: date(daysAgo: 5, hour: 18)))
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .streakKeeper }))
    }

    // MARK: - Big spender

    func test_bigSpender_inEURAtThreshold_unlocked() {
        // 100 records of €10 each = €1000 — at threshold.
        let records = (0..<100).map { index in
            record(
                date: date(daysAgo: 100 - index),
                price: Money(amount: 10, currencyCode: "EUR")
            )
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.contains(where: { $0.id == .bigSpender }))
    }

    func test_bigSpender_underThreshold_notUnlocked() {
        let records = (0..<99).map { index in
            record(
                date: date(daysAgo: 99 - index),
                price: Money(amount: 10, currencyCode: "EUR")
            )
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .bigSpender }))
    }

    func test_bigSpender_FXConvertedFromUSD_unlocked() {
        // 100 records of $11.10 = $1110; at USD 1.10 per EUR that is
        // ≈ €1009 ≥ €1000. Unlocked.
        let records = (0..<100).map { index in
            record(
                date: date(daysAgo: 100 - index),
                price: Money(amount: Decimal(string: "11.10")!, currencyCode: "USD")
            )
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            fxSnapshot: snapshotEURBase(),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.contains(where: { $0.id == .bigSpender }))
    }

    func test_bigSpender_foreignCurrencyNoFX_skipped() {
        // 100 records of $20 each → ≈ €1818 with FX, but without a
        // snapshot these are non-EUR and get skipped.
        let records = (0..<100).map { index in
            record(
                date: date(daysAgo: 100 - index),
                price: Money(amount: 20, currencyCode: "USD")
            )
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 110)),
            fxSnapshot: nil,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .bigSpender }))
    }

    // MARK: - Explorer

    func test_explorer_twentyFiveDistinctPlaces_unlocked() {
        let records = (0..<25).map { index in
            record(
                date: date(daysAgo: 30 - index),
                place: place(address: "Cafe #\(index), London")
            )
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.contains(where: { $0.id == .explorer }))
    }

    func test_explorer_addressCaseInsensitive_deduped() {
        // 10 records, but the addresses only differ by case → 5 distinct
        // places → not enough.
        let addresses = [
            "Cafe A, London", "cafe a, london",
            "Cafe B, London", "CAFE B, LONDON",
            "Cafe C, London", "cafe c, London",
            "Cafe D, London", "CAFE D, london",
            "Cafe E, London", "Cafe E, LONDON"
        ]
        let records = addresses.enumerated().map { index, address in
            record(
                date: date(daysAgo: 20 - index),
                place: place(address: address)
            )
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .explorer }))
    }

    // MARK: - Traveller

    func test_traveller_fiveDistinctCountries_unlocked() {
        let countries = ["GB", "IT", "FR", "ES", "PT"]
        let records = countries.enumerated().map { index, code in
            record(
                date: date(daysAgo: 10 - index),
                place: place(address: "Cafe in \(code)", country: code)
            )
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.contains(where: { $0.id == .traveller }))
    }

    func test_traveller_fourDistinctCountries_notUnlocked() {
        let countries = ["GB", "IT", "FR", "ES"]
        let records = countries.enumerated().map { index, code in
            record(
                date: date(daysAgo: 10 - index),
                place: place(address: "Cafe in \(code)", country: code)
            )
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .traveller }))
    }

    func test_traveller_caseInsensitiveCountry_deduped() {
        // "gb" and "GB" should count as one country.
        let records = [
            record(date: date(daysAgo: 5), place: place(address: "A", country: "gb")),
            record(date: date(daysAgo: 4), place: place(address: "B", country: "GB")),
            record(date: date(daysAgo: 3), place: place(address: "C", country: "Gb"))
        ]
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .traveller }))
    }

    func test_traveller_nilCountryCode_skipped() {
        let records = [
            record(date: date(daysAgo: 5), place: place(address: "A", country: nil)),
            record(date: date(daysAgo: 4), place: place(address: "B", country: nil)),
            record(date: date(daysAgo: 3), place: place(address: "C", country: nil)),
            record(date: date(daysAgo: 2), place: place(address: "D", country: "FR"))
        ]
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .traveller }))
    }

    // MARK: - Ordering

    func test_evaluate_ordersByCatalogDeclaration() {
        // Build a rich record set that unlocks several achievements
        // simultaneously, then assert the result honours the catalog
        // render order (newcomer → experimenter → morningPerson →
        // drinkLover → streakKeeper → bigSpender → explorer →
        // traveller). C81 dropped tier-desc ordering in favour of
        // catalog declaration order.
        var records: [Record] = []
        // True to taste: 50 cappuccino, in the morning.
        for index in 0..<50 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 200 - index, hour: 8)))
        }
        // Explorer: 25 unique addresses, recent.
        for index in 0..<25 {
            records.append(record(
                drink: "latte",
                date: date(daysAgo: 60 - index),
                place: place(address: "Unique cafe #\(index)", country: "GB")
            ))
        }
        // Traveller: 5 distinct countries.
        for (index, code) in ["IT", "FR", "ES", "PT"].enumerated() {
            records.append(record(
                drink: "espresso",
                date: date(daysAgo: 20 - index),
                place: place(address: "Cafe in \(code)", country: code)
            ))
        }

        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 10)),  // Newcomer too.
            now: Self.now,
            calendar: Self.calendar
        )

        // Walk the result; render-index must be monotonically
        // non-decreasing (catalog declaration order).
        for index in 1..<result.count {
            let prevIdx = AchievementCatalog.renderIndex(result[index - 1].id)
            let currIdx = AchievementCatalog.renderIndex(result[index].id)
            XCTAssertLessThan(
                prevIdx, currIdx,
                "Achievement at \(index - 1) (\(result[index - 1].id)) should " +
                "render before achievement at \(index) (\(result[index].id))"
            )
        }
    }

    // MARK: - Catalog coverage

    func test_catalog_entriesCoverEveryAchievementID() {
        let catalogIDs = Set(AchievementCatalog.entries.map(\.id))
        let allIDs = Set(AchievementID.allCases)
        XCTAssertEqual(catalogIDs, allIDs)
    }
}

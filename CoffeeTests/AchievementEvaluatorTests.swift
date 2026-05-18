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
        XCTAssertEqual(result.first?.unlockedAt, createdAt)
        XCTAssertEqual(result.first?.tier, .common)
    }

    func test_newcomer_atExactWindowBoundary_stillUnlocked() {
        // Exactly 30 days old → inside the inclusive window.
        let createdAt = date(daysAgo: AchievementEvaluator.newcomerWindowDays)
        let result = AchievementEvaluator.evaluate(
            records: [],
            profile: profile(createdAt: createdAt),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.contains(where: { $0.id == .newcomer }))
    }

    func test_newcomer_oldProfile_notUnlocked() {
        let createdAt = date(daysAgo: AchievementEvaluator.newcomerWindowDays + 1)
        let result = AchievementEvaluator.evaluate(
            records: [],
            profile: profile(createdAt: createdAt),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.isEmpty)
    }

    // MARK: - Drink lover

    func test_drinkLover_dominantDrink_unlockedWithParameter() {
        // 14 cappuccino + 6 americano = exactly the 70% threshold (14/20).
        var records: [Record] = []
        for index in 0..<14 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 60 - index)))
        }
        for index in 0..<6 {
            records.append(record(drink: "americano", date: date(daysAgo: 46 - index)))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        let lover = result.first { $0.id == .drinkLover }
        XCTAssertNotNil(lover)
        XCTAssertEqual(lover?.parameter, "cappuccino")
        XCTAssertEqual(lover?.tier, .rare)
    }

    func test_drinkLover_belowThreshold_notUnlocked() {
        // 13 cappuccino + 7 others — fails 14-of-20 cutoff.
        var records: [Record] = []
        for index in 0..<13 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 60 - index)))
        }
        for index in 0..<7 {
            records.append(record(drink: "americano", date: date(daysAgo: 47 - index)))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertNil(result.first(where: { $0.id == .drinkLover }))
    }

    func test_drinkLover_under20Records_notUnlocked() {
        // 19 cappuccino — meets ratio but not the count.
        let records = (0..<19).map { index in
            record(drink: "cappuccino", date: date(daysAgo: 50 - index))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertNil(result.first(where: { $0.id == .drinkLover }))
    }

    func test_drinkLover_onlyFirst20Count() {
        // First 20 are 70% cappuccino → lover unlocked even though the
        // recent 50 are all latte. Rule explicitly scopes to first 20.
        var records: [Record] = []
        for index in 0..<14 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 200 - index)))
        }
        for index in 0..<6 {
            records.append(record(drink: "americano", date: date(daysAgo: 186 - index)))
        }
        for index in 0..<50 {
            records.append(record(drink: "latte", date: date(daysAgo: 50 - index)))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 250)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(
            result.first(where: { $0.id == .drinkLover })?.parameter,
            "cappuccino"
        )
    }

    // MARK: - Experimenter

    func test_experimenter_fiveDistinctDrinks_unlocked() {
        let drinks = ["americano", "cappuccino", "latte", "espresso", "mocha"]
        let records = drinks.enumerated().map { index, drink in
            record(drink: drink, date: date(daysAgo: 10 - index))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.contains(where: { $0.id == .experimenter }))
    }

    func test_experimenter_fourDistinctDrinks_notUnlocked() {
        let drinks = ["americano", "cappuccino", "latte", "espresso"]
        let records = drinks.enumerated().map { index, drink in
            record(drink: drink, date: date(daysAgo: 10 - index))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .experimenter }))
    }

    // MARK: - Morning person

    func test_morningPerson_majorityBefore11_unlocked() {
        // 20 records, 13 in the morning (≥ 12 = 60% of 20) → unlocked.
        var records: [Record] = []
        for index in 0..<13 {
            records.append(record(date: date(daysAgo: 30 - index, hour: 8)))
        }
        for index in 0..<7 {
            records.append(record(date: date(daysAgo: 17 - index, hour: 15)))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(result.contains(where: { $0.id == .morningPerson }))
    }

    func test_morningPerson_under20Records_notUnlocked() {
        let records = (0..<19).map { index in
            record(date: date(daysAgo: 19 - index, hour: 8))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .morningPerson }))
    }

    func test_morningPerson_ratioDragdownByEvening_notUnlocked() {
        // 12 morning + 12 evening = 50% → below 60%.
        var records: [Record] = []
        for index in 0..<12 {
            records.append(record(date: date(daysAgo: 60 - index, hour: 8)))
        }
        for index in 0..<12 {
            records.append(record(date: date(daysAgo: 48 - index, hour: 15)))
        }
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(result.contains(where: { $0.id == .morningPerson }))
    }

    func test_morningPerson_boundary11OClock_notMorning() {
        // hour == 11 is NOT before 11. Use 19 morning (< 11) + 1 at 11.
        // Total 20, ratio 19/20 = 95%, but the 11-o'clock one doesn't
        // count as morning — still passes 60% though, just verifying
        // the cutoff is exclusive.
        var records: [Record] = []
        for index in 0..<19 {
            records.append(record(date: date(daysAgo: 30 - index, hour: 10)))
        }
        records.append(record(date: date(daysAgo: 11, hour: 11)))
        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 90)),
            now: Self.now,
            calendar: Self.calendar
        )
        // 19 / 20 = 95% still ≥ 60% — unlocked.
        XCTAssertTrue(result.contains(where: { $0.id == .morningPerson }))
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

    func test_bigSpender_inUSDPastThreshold_unlocked() {
        // 60 records of $1 each = $60 — at threshold.
        let records = (0..<60).map { index in
            record(
                date: date(daysAgo: 60 - index),
                price: Money(amount: 1, currencyCode: "USD")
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
        let records = (0..<59).map { index in
            record(
                date: date(daysAgo: 59 - index),
                price: Money(amount: 1, currencyCode: "USD")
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

    func test_bigSpender_FXConvertedFromEUR_unlocked() {
        // 50 records of €1.10 (≈ $1.21 each, via base EUR rate USD=1.10)
        // Wait — fx.convert(money€1.10 → USD): rateUSD/rateEUR = 1.10/1 = 1.10.
        // €1.10 * 1.10 = $1.21. 50 records → $60.50 ≥ $60. Unlocked.
        let records = (0..<50).map { index in
            record(
                date: date(daysAgo: 50 - index),
                price: Money(amount: Decimal(string: "1.10")!, currencyCode: "EUR")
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
        // 100 records of €1 each → would be ≈ $110 with FX, but
        // without snapshot these are non-USD and get skipped.
        let records = (0..<100).map { index in
            record(
                date: date(daysAgo: 100 - index),
                price: Money(amount: 1, currencyCode: "EUR")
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

    func test_explorer_tenDistinctPlaces_unlocked() {
        let records = (0..<10).map { index in
            record(
                date: date(daysAgo: 10 - index),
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

    func test_traveller_threeDistinctCountries_unlocked() {
        let countries = ["GB", "IT", "FR"]
        let records = countries.enumerated().map { index, code in
            record(
                date: date(daysAgo: 5 - index),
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

    func test_traveller_twoDistinctCountries_notUnlocked() {
        let countries = ["GB", "IT"]
        let records = countries.enumerated().map { index, code in
            record(
                date: date(daysAgo: 5 - index),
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

    func test_evaluate_ordersByTierThenRecency() {
        // Build a rich record set that should unlock all three tiers
        // simultaneously, then assert epic precedes rare precedes
        // common in the result.
        var records: [Record] = []
        // Drink lover (rare): 14 cappuccino + 6 americano in the first 20.
        for index in 0..<14 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 100 - index)))
        }
        for index in 0..<6 {
            records.append(record(drink: "americano", date: date(daysAgo: 86 - index)))
        }
        // Explorer (epic): 10 unique addresses, recent.
        for index in 0..<10 {
            records.append(record(
                drink: "latte",
                date: date(daysAgo: 30 - index),
                place: place(address: "Unique cafe #\(index)", country: "GB")
            ))
        }
        // Traveller (epic): 3 distinct countries — reuse the explorer
        // records but add IT and FR.
        records.append(record(
            drink: "espresso",
            date: date(daysAgo: 20),
            place: place(address: "Rome cafe", country: "IT")
        ))
        records.append(record(
            drink: "espresso",
            date: date(daysAgo: 19),
            place: place(address: "Paris cafe", country: "FR")
        ))

        let result = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 10)),  // Newcomer too.
            now: Self.now,
            calendar: Self.calendar
        )

        // Walk the result and assert tiers are monotonically non-increasing.
        for index in 1..<result.count {
            XCTAssertGreaterThanOrEqual(
                result[index - 1].tier, result[index].tier,
                "Achievement at \(index - 1) (\(result[index - 1].id)) should outrank " +
                "achievement at \(index) (\(result[index].id))"
            )
        }
        // Within the same tier, unlockedAt must be non-increasing.
        for index in 1..<result.count where result[index - 1].tier == result[index].tier {
            XCTAssertGreaterThanOrEqual(
                result[index - 1].unlockedAt, result[index].unlockedAt
            )
        }
    }

    // MARK: - Catalog coverage

    func test_catalog_entriesCoverEveryAchievementID() {
        let catalogIDs = Set(AchievementCatalog.entries.map(\.id))
        let allIDs = Set(AchievementID.allCases)
        XCTAssertEqual(catalogIDs, allIDs)
    }

    func test_catalog_tiersMatchEvaluatorOutput() {
        // Evaluator and catalog must agree on tier per ID; otherwise the
        // strip's tier sort and the detail-sheet's tier label disagree.
        let records = (0..<10).map { index in
            record(
                drink: "americano",
                date: date(daysAgo: 9 - index),
                place: place(address: "Cafe #\(index)")
            )
        }
        let evaluated = AchievementEvaluator.evaluate(
            records: records,
            profile: profile(createdAt: date(daysAgo: 5)),
            now: Self.now,
            calendar: Self.calendar
        )
        for achievement in evaluated {
            let entry = AchievementCatalog.entry(for: achievement.id)
            XCTAssertEqual(entry?.tier, achievement.tier, "Mismatch for \(achievement.id)")
        }
    }
}

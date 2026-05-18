import XCTest
@testable import Coffee

/// C69 polish v1 — pure-core tests for `AchievementDetailStats`,
/// the narrative-stat helper that powers the row between description
/// and "Unlocked on …" in `AchievementDetailSheet`.
///
/// Tests pin `now` and a UTC `gregorian` calendar so streak / day
/// math is deterministic across CI runners. Records and the profile
/// use focused helpers identical in shape to `AchievementEvaluatorTests`
/// — keeping fixtures parallel makes it easy to cross-check rules
/// vs. stats when copy-tweaking.
final class AchievementDetailStatsTests: XCTestCase {

    // MARK: - Reference clock & calendar

    /// 2026-05-15T12:00:00Z. Same anchor as `AchievementEvaluatorTests`.
    private static let now = Date(timeIntervalSince1970: 1_779_192_000)

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    // MARK: - Helpers

    private func profile(createdAt: Date, baseCurrency: String = "USD") -> UserProfile {
        UserProfile(
            userID: "u",
            firstName: "T",
            lastName: nil,
            countryCode: "GB",
            baseCurrencyCode: baseCurrency,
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

    private func date(daysAgo days: Int, hour: Int = 12) -> Date {
        let dayStart = Self.calendar.date(
            byAdding: .day, value: -days, to: Self.now
        )!
        return Self.calendar.date(
            bySettingHour: hour, minute: 0, second: 0, of: dayStart
        )!
    }

    private func place(address: String, country: String? = "GB") -> Location.Place {
        Location.Place(
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: address,
            countryCode: country,
            placeTypeID: "cafe"
        )
    }

    private func snapshotUSDBase() -> FXSnapshot {
        FXSnapshot(
            date: Self.now,
            base: "USD",
            fetchedAt: Self.now,
            source: "test",
            rates: [
                "EUR": Decimal(string: "0.90")!,
                "RUB": Decimal(string: "90.0")!
            ]
        )
    }

    // MARK: - Newcomer

    func test_newcomer_daysSinceJoined_returnsCalendarDelta() {
        let achievement = Achievement(id: .newcomer, tier: .common, unlockedAt: date(daysAgo: 5))
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: [],
            profile: profile(createdAt: date(daysAgo: 5)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(stat, .daysSinceJoined(5))
    }

    func test_newcomer_freshProfile_returnsZero() {
        // Profile created at the exact "now" instant — start-of-day on
        // both sides collapses the delta to 0 calendar days.
        let achievement = Achievement(id: .newcomer, tier: .common, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: [],
            profile: profile(createdAt: Self.now),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(stat, .daysSinceJoined(0))
    }

    // MARK: - Experimenter

    func test_experimenter_countsDistinctDrinkTypes() {
        let records = [
            record(drink: "americano", date: date(daysAgo: 0)),
            record(drink: "espresso", date: date(daysAgo: 1)),
            record(drink: "cappuccino", date: date(daysAgo: 2)),
            record(drink: "americano", date: date(daysAgo: 3))
        ]
        let achievement = Achievement(id: .experimenter, tier: .common, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(stat, .distinctDrinkTypes(3))
    }

    func test_experimenter_emptyRecords_returnsNil() {
        let achievement = Achievement(id: .experimenter, tier: .common, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: [],
            profile: profile(createdAt: date(daysAgo: 60)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertNil(stat)
    }

    // MARK: - Morning person

    func test_morningPerson_returnsRoundedPercent() {
        // 3 morning (9:00) + 1 afternoon (14:00) = 75%.
        let records = [
            record(date: date(daysAgo: 0, hour: 9)),
            record(date: date(daysAgo: 1, hour: 9)),
            record(date: date(daysAgo: 2, hour: 9)),
            record(date: date(daysAgo: 3, hour: 14))
        ]
        let achievement = Achievement(id: .morningPerson, tier: .common, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(stat, .morningPercent(75))
    }

    // MARK: - Drink lover

    func test_drinkLover_countAndPercent_forDominantType() {
        // 7 cappuccinos out of 10 total = 70%.
        var records: [Record] = []
        for index in 0..<7 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: index)))
        }
        for index in 7..<10 {
            records.append(record(drink: "americano", date: date(daysAgo: index)))
        }
        let achievement = Achievement(
            id: .drinkLover, tier: .rare, unlockedAt: Self.now, parameter: "cappuccino"
        )
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(stat, .drinkLoverShare(count: 7, percent: 70))
    }

    func test_drinkLover_missingParameter_returnsNil() {
        // Should never happen in practice (evaluator always emits the
        // parameter), but defensive — view layer expects nil-safety.
        let achievement = Achievement(id: .drinkLover, tier: .rare, unlockedAt: Self.now, parameter: nil)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: [record(date: date(daysAgo: 0))],
            profile: profile(createdAt: date(daysAgo: 60)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertNil(stat)
    }

    // MARK: - Streak keeper

    func test_streakKeeper_longestRun_isReturned() {
        // 5-day run + gap + 3-day run + gap + 7-day run.
        let dayOffsets = [0, 1, 2, 3, 4] + [10, 11, 12] + [20, 21, 22, 23, 24, 25, 26]
        let records = dayOffsets.map { record(date: date(daysAgo: $0)) }
        let achievement = Achievement(id: .streakKeeper, tier: .rare, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(stat, .longestStreak(7))
    }

    // MARK: - Big spender

    func test_bigSpender_sumsBaseCurrencyDirectly() {
        let records = [
            record(date: date(daysAgo: 0), price: Money(amount: 5, currencyCode: "USD")),
            record(date: date(daysAgo: 1), price: Money(amount: 3, currencyCode: "USD"))
        ]
        let achievement = Achievement(id: .bigSpender, tier: .rare, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60), baseCurrency: "USD"),
            fxSnapshot: snapshotUSDBase(),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(stat, .lifetimeSpend(Money(amount: 8, currencyCode: "USD")))
    }

    func test_bigSpender_convertsForeignCurrencyViaFX() {
        // 10 EUR @ 0.90 → 11.1111… USD. The FX layer's rounding may
        // adjust; we just assert "more than 10 USD" semantics by
        // verifying total > 10.
        let records = [
            record(date: date(daysAgo: 0), price: Money(amount: 10, currencyCode: "EUR"))
        ]
        let achievement = Achievement(id: .bigSpender, tier: .rare, unlockedAt: Self.now)
        guard case .lifetimeSpend(let money)? = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60), baseCurrency: "USD"),
            fxSnapshot: snapshotUSDBase(),
            now: Self.now,
            calendar: Self.calendar
        ) else {
            XCTFail("expected lifetimeSpend stat")
            return
        }
        XCTAssertEqual(money.currencyCode, "USD")
        XCTAssertGreaterThan(money.amount, Decimal(10))
    }

    func test_bigSpender_noConvertibleRecords_returnsNil() {
        // Foreign currency + no FX → nothing to sum, helper returns nil.
        let records = [
            record(date: date(daysAgo: 0), price: Money(amount: 10, currencyCode: "EUR"))
        ]
        let achievement = Achievement(id: .bigSpender, tier: .rare, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60), baseCurrency: "USD"),
            fxSnapshot: nil,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertNil(stat)
    }

    // MARK: - Explorer

    func test_explorer_countsDistinctNormalisedAddresses() {
        let records = [
            record(date: date(daysAgo: 0), place: place(address: "Cafe One, London")),
            record(date: date(daysAgo: 1), place: place(address: "  cafe one, london  ")),
            record(date: date(daysAgo: 2), place: place(address: "Cafe Two, Paris"))
        ]
        let achievement = Achievement(id: .explorer, tier: .epic, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60)),
            now: Self.now,
            calendar: Self.calendar
        )
        // Whitespace-trimmed + lowercased dedupes Cafe One ↔ "  cafe one  ".
        XCTAssertEqual(stat, .distinctPlaces(2))
    }

    // MARK: - Traveller

    func test_traveller_countsDistinctCountriesCaseInsensitive() {
        let records = [
            record(date: date(daysAgo: 0), place: place(address: "a", country: "gb")),
            record(date: date(daysAgo: 1), place: place(address: "b", country: "GB")),
            record(date: date(daysAgo: 2), place: place(address: "c", country: "fr")),
            record(date: date(daysAgo: 3), place: place(address: "d", country: nil))
        ]
        let achievement = Achievement(id: .traveller, tier: .epic, unlockedAt: Self.now)
        let stat = AchievementDetailStats.stat(
            for: achievement,
            records: records,
            profile: profile(createdAt: date(daysAgo: 60)),
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(stat, .distinctCountries(2))
    }

    // MARK: - Catalog parity sanity

    func test_everyAchievementID_returnsStatOrNil_neverThrows() {
        // Defensive sanity: feed each AchievementID through with empty
        // records + bare profile. The helper must return a stat or nil
        // (no crashes, no preconditions).
        for id in AchievementID.allCases {
            let achievement = Achievement(
                id: id,
                tier: AchievementCatalog.entry(for: id)?.tier ?? .common,
                unlockedAt: Self.now,
                parameter: id == .drinkLover ? "americano" : nil
            )
            _ = AchievementDetailStats.stat(
                for: achievement,
                records: [],
                profile: profile(createdAt: Self.now),
                fxSnapshot: nil,
                now: Self.now,
                calendar: Self.calendar
            )
        }
    }
}

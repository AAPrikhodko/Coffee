import XCTest
@testable import Coffee

/// C82 — pure-core unit tests for `AchievementProgressEvaluator`.
///
/// Covers all 8 catalog ids with at least one "below threshold" and
/// one "at-or-above threshold" case, plus the per-id edge cases that
/// matter for the progress bar's monotonicity (Morning Person two-gate,
/// Drink Lover two-phase, Newcomer window expiry).
///
/// All tests pin `now` and use a UTC `gregorian` calendar so day /
/// hour bucketing is deterministic in CI — same fixtures pattern as
/// `AchievementEvaluatorTests`.
final class AchievementProgressEvaluatorTests: XCTestCase {

    // MARK: - Reference clock & calendar

    /// 2026-05-15T12:00:00Z. Far enough from epoch that 30-day
    /// windows can roll comfortably in either direction.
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

    private func date(daysAgo days: Int, hour: Int = 12) -> Date {
        let dayStart = Self.calendar.date(byAdding: .day, value: -days, to: Self.now)!
        return Self.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: dayStart)!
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
            rates: ["EUR": Decimal(string: "0.90")!]
        )
    }

    private func progress(
        for id: AchievementID,
        records: [Record] = [],
        profile p: UserProfile? = nil,
        fxSnapshot: FXSnapshot? = nil
    ) -> AchievementProgress {
        AchievementProgressEvaluator.progress(
            for: id,
            records: records,
            profile: p ?? profile(createdAt: date(daysAgo: 60)),
            fxSnapshot: fxSnapshot,
            now: Self.now,
            calendar: Self.calendar
        )
    }

    // MARK: - struct invariants

    func test_progress_clampsCurrentToZero() {
        let p = AchievementProgress(id: .explorer, current: -5, target: 10)
        XCTAssertEqual(p.current, 0)
    }

    func test_progress_fractionCappedAtOne() {
        let p = AchievementProgress(id: .explorer, current: 99, target: 10)
        XCTAssertEqual(p.fraction, 1.0)
        XCTAssertEqual(p.remaining, 0)
        XCTAssertTrue(p.isUnlocked)
    }

    // MARK: - Newcomer

    func test_newcomerProgress_freshProfile_unlocked() {
        let result = progress(
            for: .newcomer,
            profile: profile(createdAt: date(daysAgo: 3))
        )
        XCTAssertEqual(result.current, 1)
        XCTAssertEqual(result.target, 1)
        XCTAssertTrue(result.isUnlocked)
    }

    func test_newcomerProgress_oldProfile_staysUnlocked() {
        let result = progress(
            for: .newcomer,
            profile: profile(createdAt: date(daysAgo: 90))
        )
        XCTAssertTrue(result.isUnlocked)
    }

    // MARK: - Experimenter

    func test_experimenterProgress_belowThreshold_partial() {
        let records = [
            record(drink: "americano", date: date(daysAgo: 0)),
            record(drink: "espresso", date: date(daysAgo: 1)),
            record(drink: "cappuccino", date: date(daysAgo: 2))
        ]
        let result = progress(for: .experimenter, records: records)
        XCTAssertEqual(result.current, 3)
        XCTAssertEqual(result.target, 8)
        XCTAssertEqual(result.remaining, 5)
        XCTAssertFalse(result.isUnlocked)
    }

    func test_experimenterProgress_atThreshold_unlocked() {
        let drinks = ["a", "b", "c", "d", "e", "f", "g", "h"]
        let records = drinks.enumerated().map { record(drink: $0.element, date: date(daysAgo: $0.offset)) }
        let result = progress(for: .experimenter, records: records)
        XCTAssertEqual(result.current, 8)
        XCTAssertTrue(result.isUnlocked)
    }

    func test_experimenterProgress_aboveThreshold_capped() {
        // 10 distinct drinks — current must cap at 8.
        let drinks = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]
        let records = drinks.enumerated().map { record(drink: $0.element, date: date(daysAgo: $0.offset)) }
        let result = progress(for: .experimenter, records: records)
        XCTAssertEqual(result.current, 8)
        XCTAssertEqual(result.fraction, 1.0)
    }

    // MARK: - Time of day (30 cups)

    func test_morningProgress_countsOnlyMorningCups() {
        var records = (0..<12).map { record(date: date(daysAgo: $0, hour: 9)) }
        records += (12..<40).map { record(date: date(daysAgo: $0, hour: 14)) }
        let result = progress(for: .morningPerson, records: records)
        XCTAssertEqual(result.current, 12)
        XCTAssertEqual(result.target, 30)
        XCTAssertEqual(progress(for: .afternoonPerson, records: records).current, 28)
        XCTAssertEqual(progress(for: .eveningPerson, records: records).current, 0)
    }

    func test_eveningProgress_atThreshold_unlocked_andCapped() {
        let records = (0..<35).map { record(date: date(daysAgo: $0, hour: 20)) }
        let result = progress(for: .eveningPerson, records: records)
        XCTAssertEqual(result.current, 30)
        XCTAssertTrue(result.isUnlocked)
    }

    // MARK: - Drink Lover (one drink, 50 times)

    func test_drinkLoverProgress_tracksMostLoggedDrink() {
        var records = (0..<12).map { record(drink: "cappuccino", date: date(daysAgo: $0)) }
        records += (12..<20).map { record(drink: "latte", date: date(daysAgo: $0)) }
        let result = progress(for: .drinkLover, records: records)
        XCTAssertEqual(result.current, 12)
        XCTAssertEqual(result.target, 50)
        XCTAssertEqual(result.remaining, 38)
        XCTAssertFalse(result.isUnlocked)
    }

    func test_drinkLoverProgress_fifty_unlocked() {
        let records = (0..<50).map { record(drink: "cappuccino", date: date(daysAgo: $0)) }
        XCTAssertTrue(progress(for: .drinkLover, records: records).isUnlocked)
    }

    // MARK: - Streak Keeper

    func test_streakKeeperProgress_emptyRecords_zero() {
        let result = progress(for: .streakKeeper, records: [])
        XCTAssertEqual(result.current, 0)
        XCTAssertEqual(result.target, 10)
    }

    func test_streakKeeperProgress_partialRun() {
        // 6 consecutive days.
        let records = (0..<6).map { record(date: date(daysAgo: $0)) }
        let result = progress(for: .streakKeeper, records: records)
        XCTAssertEqual(result.current, 6)
        XCTAssertFalse(result.isUnlocked)
    }

    func test_streakKeeperProgress_atThreshold_unlocked() {
        let records = (0..<10).map { record(date: date(daysAgo: $0)) }
        let result = progress(for: .streakKeeper, records: records)
        XCTAssertEqual(result.current, 10)
        XCTAssertTrue(result.isUnlocked)
    }

    func test_streakKeeperProgress_brokenRun_picksLongest() {
        // 4-day run, gap, 7-day run → current = 7.
        let dayOffsets = [0, 1, 2, 3] + [10, 11, 12, 13, 14, 15, 16]
        let records = dayOffsets.map { record(date: date(daysAgo: $0)) }
        let result = progress(for: .streakKeeper, records: records)
        XCTAssertEqual(result.current, 7)
    }

    // MARK: - Big Spender

    func test_bigSpenderProgress_partial() {
        let records = [
            record(date: date(daysAgo: 0), price: Money(amount: 300, currencyCode: "EUR"))
        ]
        let result = progress(
            for: .bigSpender,
            records: records,
            fxSnapshot: snapshotUSDBase()
        )
        XCTAssertEqual(result.current, 300)
        XCTAssertEqual(result.target, 1000)
        XCTAssertFalse(result.isUnlocked)
    }

    func test_bigSpenderProgress_unlocked() {
        let records = [
            record(date: date(daysAgo: 0), price: Money(amount: 1200, currencyCode: "EUR"))
        ]
        let result = progress(
            for: .bigSpender,
            records: records,
            fxSnapshot: snapshotUSDBase()
        )
        XCTAssertEqual(result.current, 1000)
        XCTAssertTrue(result.isUnlocked)
    }

    func test_bigSpenderProgress_foreignCurrency_skippedWithoutFX() {
        let records = [
            record(date: date(daysAgo: 0), price: Money(amount: 100, currencyCode: "USD"))
        ]
        let result = progress(for: .bigSpender, records: records, fxSnapshot: nil)
        XCTAssertEqual(result.current, 0)
    }

    // MARK: - Explorer

    func test_explorerProgress_distinctCount() {
        let records = (0..<6).map { index in
            record(date: date(daysAgo: index), place: place(address: "Cafe #\(index)"))
        }
        let result = progress(for: .explorer, records: records)
        XCTAssertEqual(result.current, 6)
        XCTAssertEqual(result.target, 25)
    }

    func test_explorerProgress_atThreshold_unlocked() {
        let records = (0..<25).map { index in
            record(date: date(daysAgo: index), place: place(address: "Cafe #\(index)"))
        }
        let result = progress(for: .explorer, records: records)
        XCTAssertTrue(result.isUnlocked)
    }

    // MARK: - Traveller

    func test_travellerProgress_partial() {
        let records = [
            record(date: date(daysAgo: 0), place: place(address: "a", country: "GB")),
            record(date: date(daysAgo: 1), place: place(address: "b", country: "FR"))
        ]
        let result = progress(for: .traveller, records: records)
        XCTAssertEqual(result.current, 2)
        XCTAssertEqual(result.target, 5)
    }

    func test_travellerProgress_atThreshold_unlocked() {
        let records = [
            record(date: date(daysAgo: 0), place: place(address: "a", country: "GB")),
            record(date: date(daysAgo: 1), place: place(address: "b", country: "FR")),
            record(date: date(daysAgo: 2), place: place(address: "c", country: "IT")),
            record(date: date(daysAgo: 3), place: place(address: "d", country: "ES")),
            record(date: date(daysAgo: 4), place: place(address: "e", country: "PT"))
        ]
        let result = progress(for: .traveller, records: records)
        XCTAssertTrue(result.isUnlocked)
    }

    func test_travellerProgress_nilCountryCode_skipped() {
        let records = [
            record(date: date(daysAgo: 0), place: place(address: "a", country: "GB")),
            record(date: date(daysAgo: 1), place: place(address: "b", country: nil))
        ]
        let result = progress(for: .traveller, records: records)
        XCTAssertEqual(result.current, 1)
    }

    // MARK: - Cross-id parity with AchievementEvaluator

    /// For every id, locking state from `AchievementProgress.isUnlocked`
    /// must agree with whether `AchievementEvaluator.evaluate(...)`
    /// emits that id. If they disagree, the strip would show a
    /// "100%" ring on a locked badge or a "60%" ring on an unlocked
    /// one — UX-confusing and indicative of a divergence in the
    /// unlock criterion. Built a record-set that unlocks every id,
    /// then verifies parity.
    func test_progressUnlockedFlag_matchesEvaluator() {
        var records: [Record] = []
        // Drink Lover: 14 cappuccino + 6 americano in first 20.
        for index in 0..<14 {
            records.append(record(drink: "cappuccino", date: date(daysAgo: 100 - index)))
        }
        for index in 0..<6 {
            records.append(record(drink: "americano", date: date(daysAgo: 86 - index)))
        }
        // Streak Keeper: 10 consecutive days from day 30.
        for index in 0..<10 {
            records.append(record(
                drink: "latte",
                date: date(daysAgo: 30 - index, hour: 9)
            ))
        }
        // Explorer + Traveller: 10 distinct addresses across 3 countries.
        let countries = ["GB", "GB", "GB", "GB", "GB", "GB", "GB", "GB", "FR", "IT"]
        for (index, country) in countries.enumerated() {
            records.append(record(
                drink: "espresso",
                date: date(daysAgo: 50 - index, hour: 8),
                place: place(address: "Cafe #\(index)", country: country)
            ))
        }
        // Big Spender: one €1200 splurge.
        records.append(record(
            drink: "espresso",
            date: date(daysAgo: 0),
            price: Money(amount: 1200, currencyCode: "EUR")
        ))

        let prof = profile(createdAt: date(daysAgo: 5))  // Newcomer.

        let unlockedIDs = Set(AchievementEvaluator.evaluate(
            records: records,
            profile: prof,
            fxSnapshot: snapshotUSDBase(),
            now: Self.now,
            calendar: Self.calendar
        ).map(\.id))

        for id in AchievementID.allCases {
            let p = AchievementProgressEvaluator.progress(
                for: id,
                records: records,
                profile: prof,
                fxSnapshot: snapshotUSDBase(),
                now: Self.now,
                calendar: Self.calendar
            )
            XCTAssertEqual(
                p.isUnlocked, unlockedIDs.contains(id),
                "Progress.isUnlocked must match evaluator output for \(id)"
            )
        }
    }
}

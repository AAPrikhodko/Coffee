import SwiftUI
import XCTest
@testable import Coffee

/// Locks the three-line `HomeInsightTile` mapping (C113 polish):
/// eyebrow, bold primary answer, one short secondary fact.
///
/// Tests avoid resolving `Text` to a `String` — they assert on shape
/// (secondary presence, `primaryIsNumeric`). Plain-string helpers
/// (`relativeDayString`, `biggestSpendHeroString`) are checked by value.
final class HomeInsightContentBuilderTileTests: XCTestCase {

    // MARK: - Helpers

    private static let now = Date(timeIntervalSince1970: 1_779_192_000)

    private func drinkLookup(_ id: String) -> String? {
        switch id {
        case "americano": return "Americano"
        case "latte": return "Latte"
        default: return nil
        }
    }

    private func placeLookup(_ id: String) -> String? {
        switch id {
        case "cafe": return "Café"
        case "home": return "Home"
        default: return nil
        }
    }

    private func tile(
        for insight: HomeInsight
    ) -> HomeInsightContentBuilder.TileContent {
        HomeInsightContentBuilder.tile(
            for: insight,
            drinkTypeName: drinkLookup,
            placeTypeName: placeLookup,
            now: Self.now
        )
    }

    // MARK: - Tile shape per kind

    func test_lifetime_primaryIsCups_secondaryIsSpent() {
        let content = tile(for: .lifetime(
            totalCups: 47,
            totalSpent: Money(amount: 142, currencyCode: "USD"),
            unconvertedCount: 0,
            sparklineWindow: .daily(cupsPerDay: Array(repeating: 0, count: 30))
        ))

        XCTAssertTrue(content.primaryIsNumeric)
        XCTAssertNotNil(content.secondary, "lifetime secondary carries the total spent")
    }

    func test_biggestSpend_primaryIsPrice() {
        let content = tile(for: .biggestSpend(
            originalPrice: Money(amount: 7, currencyCode: "EUR"),
            convertedPrice: Money(amount: 7.50, currencyCode: "USD"),
            drinkTypeID: "latte",
            cityName: "Berlin",
            date: Self.now,
            topSpends: []
        ))

        XCTAssertTrue(content.primaryIsNumeric, "primary is the price, not the drink")
        XCTAssertNotNil(content.secondary)
    }

    func test_biggestSpend_withoutCity_keepsDrinkInSecondary() {
        let content = tile(for: .biggestSpend(
            originalPrice: Money(amount: 7, currencyCode: "EUR"),
            convertedPrice: Money(amount: 7.50, currencyCode: "USD"),
            drinkTypeID: "latte",
            cityName: nil,
            date: Self.now,
            topSpends: []
        ))

        XCTAssertNotNil(content.secondary)
    }

    func test_latestSip_primaryIsWhen_secondaryIsWhatAndPrice() {
        let record = Record.fixture(
            drinkTypeID: "americano",
            price: Money(amount: 4.50, currencyCode: "USD"),
            date: Self.now
        )
        let content = tile(for: .latestSip(record: record))

        XCTAssertFalse(content.primaryIsNumeric)
        XCTAssertNotNil(content.secondary)
    }

    func test_nameKinds_carrySecondaryFact() {
        let cases: [HomeInsight] = [
            .favouriteDrink(
                drinkTypeID: "americano",
                count: 14,
                totalCups: 47,
                runnerUpID: nil,
                runnerUpCount: nil,
                otherDistinctDrinkCount: 0
            ),
            .favouriteCity(
                cityName: "Berlin",
                countryCode: "DE",
                count: 30,
                totalCups: 47,
                runnerUpCityName: nil,
                runnerUpCount: nil,
                otherDistinctCityCount: 0
            ),
            .favouritePlaceType(
                placeTypeID: "cafe",
                count: 30,
                totalCups: 47,
                runnerUpPlaceTypeID: nil,
                runnerUpCount: nil,
                otherDistinctPlaceCount: 0
            ),
            .timeOfDayPattern(
                bucket: .morning,
                share: 0.6,
                bucketCounts: [.morning: 30, .afternoon: 10, .evening: 7],
                totalCount: 47
            ),
            .bestRatedDrink(
                drinkTypeID: "latte",
                averageRating: 4.5,
                ratedCount: 12,
                ratingCounts: [0, 0, 1, 4, 7]
            )
        ]

        for insight in cases {
            let content = tile(for: insight)
            XCTAssertFalse(content.primaryIsNumeric, "\(insight.kind) primary is a name")
            XCTAssertNotNil(content.secondary, "\(insight.kind) must carry its secondary fact")
        }
    }

    func test_currentStreak_secondaryReflectsRun() {
        let active = tile(for: .currentStreak(
            activeDays: 5,
            longestEverDays: 12,
            cupsByDayLast14: Array(repeating: 0, count: 14)
        ))
        XCTAssertNotNil(active.secondary, "secondary should carry the record to beat")

        let personalBest = tile(for: .currentStreak(
            activeDays: 12,
            longestEverDays: 12,
            cupsByDayLast14: Array(repeating: 1, count: 14)
        ))
        XCTAssertNotNil(personalBest.secondary)

        let broken = tile(for: .currentStreak(
            activeDays: 0,
            longestEverDays: 0,
            cupsByDayLast14: Array(repeating: 0, count: 14)
        ))
        XCTAssertNil(broken.secondary)
    }

    // MARK: - relativeDayString

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func relativeDay(_ date: Date, now: Date) -> String {
        HomeInsightContentBuilder.relativeDayString(
            from: date,
            now: now,
            calendar: Self.utc,
            locale: Locale(identifier: "en_US")
        )
    }

    private func utcDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        Self.utc.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func test_relativeDay_sameDay_isToday_evenHoursApart() {
        XCTAssertEqual(relativeDay(utcDate(2026, 11, 25, 0, 5), now: utcDate(2026, 11, 25, 23, 0)), "Today")
    }

    func test_relativeDay_acrossMidnight_isYesterday() {
        XCTAssertEqual(relativeDay(utcDate(2026, 11, 24, 23, 50), now: utcDate(2026, 11, 25, 0, 10)), "Yesterday")
    }

    func test_relativeDay_daysMonthsYears() {
        let now = utcDate(2026, 11, 25)
        XCTAssertEqual(relativeDay(utcDate(2026, 11, 22), now: now), "3 days ago")
        XCTAssertEqual(relativeDay(utcDate(2026, 9, 20), now: now), "2 months ago")
        XCTAssertEqual(relativeDay(utcDate(2024, 10, 1), now: now), "2 years ago")
    }

    func test_relativeDay_futureDate_clampsToToday() {
        XCTAssertEqual(relativeDay(utcDate(2026, 11, 27), now: utcDate(2026, 11, 25)), "Today")
    }

    // MARK: - biggestSpendHeroString

    func test_biggestSpendHero_sameCurrency_showsSinglePrice() {
        let price = Money(amount: 5, currencyCode: "USD")
        XCTAssertEqual(
            HomeInsightContentBuilder.biggestSpendHeroString(original: price, converted: price),
            price.formatted()
        )
    }

    func test_biggestSpendHero_foreignCurrency_appendsOriginal() {
        let original = Money(amount: 7, currencyCode: "EUR")
        let converted = Money(amount: 7.50, currencyCode: "USD")
        XCTAssertEqual(
            HomeInsightContentBuilder.biggestSpendHeroString(original: original, converted: converted),
            "\(converted.formatted()) · \(original.formatted())"
        )
    }
}

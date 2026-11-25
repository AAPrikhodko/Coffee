import SwiftUI
import XCTest
@testable import Coffee

/// **C93** — locks the unified `HomeInsightTile` mapping per kind.
///
/// What this protects
/// ------------------
///
/// The pre-C93 `HomeInsightContentBuilder.tile(...)` produced a
/// shape with no trailing slot — every `TileContent` carried only
/// `(symbolName, title, primary, secondary, primaryIsNumeric)`. C93
/// added `trailing: TileContent.Trailing?` so kinds with a clear
/// "secondary number that belongs to the primary headline"
/// (lifetime → spent, biggestSpend → price, bestRatedDrink →
/// `★ X.X`, latestSip → record price) can right-align it with
/// monospaced digits.
///
/// These tests pin **which** kinds carry a trailing value and which
/// don't. Regressions show up if a future change drops the trailing
/// for `lifetime` (would lose the "spent" headline) or accidentally
/// adds one for `favouriteDrink` / `favouriteCity` /
/// `favouritePlaceType` / `currentStreak` / `timeOfDayPattern`
/// (would break the "share-only" rhythm where the percent already
/// sits in the secondary line).
///
/// Tests deliberately avoid resolving `Text` to a `String` (no
/// `Text._unsafeStringValue` shenanigans) — we only assert on the
/// **shape** of the output (presence/absence of trailing,
/// `isNumeric` flags, which symbol the catalog picks). The actual
/// localised copy is the responsibility of the xcstrings catalog
/// and the per-kind hero/sub keys, which already have coverage in
/// `HomeInsightEvaluatorTests` via the evaluator-shape contract.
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
            placeTypeName: placeLookup
        )
    }

    // MARK: - Trailing presence per kind

    /// `lifetime` exposes `totalSpent` as a numeric trailing value.
    /// Two-line collapse (no secondary) is intentional — the tile
    /// reads as "X cups · {spent}" and a third line would just be
    /// noise.
    func test_lifetime_trailingIsTotalSpent_secondaryNil() {
        let content = tile(for: .lifetime(
            totalCups: 47,
            totalSpent: Money(amount: 142, currencyCode: "USD"),
            unconvertedCount: 0,
            sparklineWindow: .daily(cupsPerDay: Array(repeating: 0, count: 30))
        ))

        XCTAssertNil(content.secondary, "lifetime tile should not carry a secondary line")
        XCTAssertNotNil(content.trailing, "lifetime tile must surface totalSpent in the trailing slot")
        XCTAssertTrue(content.trailing?.isNumeric == true, "trailing spent must be numeric for monospaced digits")
        XCTAssertTrue(content.primaryIsNumeric, "primary cup count is numeric")
    }

    func test_lifetime_convertedSpend_addsAtCurrentRateLine() {
        let content = HomeInsightContentBuilder.tile(
            for: .lifetime(
                totalCups: 2,
                totalSpent: Money(amount: 10, currencyCode: "USD"),
                unconvertedCount: 0,
                sparklineWindow: .daily(cupsPerDay: Array(repeating: 0, count: 30))
            ),
            drinkTypeName: drinkLookup,
            placeTypeName: placeLookup,
            spentAtCurrentRate: true
        )
        XCTAssertNotNil(content.secondary)
    }

    /// `biggestSpend` puts the converted price in the trailing slot
    /// (the actual "how much" — most glance-worthy stat for the
    /// kind). Secondary carries city + relative date when the city
    /// is known.
    func test_biggestSpend_trailingIsConvertedPrice() {
        let content = tile(for: .biggestSpend(
            originalPrice: Money(amount: 7, currencyCode: "EUR"),
            convertedPrice: Money(amount: 7.50, currencyCode: "USD"),
            drinkTypeID: "latte",
            cityName: "Berlin",
            date: Self.now,
            topSpends: []
        ))

        XCTAssertNotNil(content.secondary, "biggestSpend with city must show city + date in secondary")
        XCTAssertNotNil(content.trailing)
        XCTAssertTrue(content.trailing?.isNumeric == true)
        XCTAssertFalse(content.primaryIsNumeric, "primary is the drink name, not the price")
    }

    /// `biggestSpend` with no city falls back to date-only
    /// secondary — never empty (relative time is always available).
    func test_biggestSpend_secondaryFallsBackToDate_whenCityMissing() {
        let content = tile(for: .biggestSpend(
            originalPrice: Money(amount: 7, currencyCode: "EUR"),
            convertedPrice: Money(amount: 7.50, currencyCode: "USD"),
            drinkTypeID: "latte",
            cityName: nil,
            date: Self.now,
            topSpends: []
        ))

        XCTAssertNotNil(content.secondary, "secondary line must remain populated even without city")
        XCTAssertNotNil(content.trailing)
    }

    /// `bestRatedDrink` puts the average rating ("★ 4.5") in the
    /// trailing slot. Primary is the drink name; secondary is the
    /// "%@★ across %lld ratings" fact.
    func test_bestRatedDrink_trailingCarriesAverage() {
        let content = tile(for: .bestRatedDrink(
            drinkTypeID: "latte",
            averageRating: 4.5,
            ratedCount: 12,
            ratingCounts: [0, 0, 1, 4, 7]
        ))

        XCTAssertNotNil(content.trailing)
        XCTAssertTrue(content.trailing?.isNumeric == true)
        XCTAssertNotNil(content.secondary)
        XCTAssertFalse(content.primaryIsNumeric)
    }

    /// `latestSip` is rendered by `HomeLatestSipFooter` in the
    /// real UI but the tile builder still produces a defensive
    /// fallback shape. The fallback must surface the record price
    /// in the trailing slot so a future caller routing latestSip
    /// through the unified tile doesn't lose the most useful
    /// number.
    func test_latestSip_defensive_trailingIsRecordPrice() {
        let record = Record.fixture(
            drinkTypeID: "americano",
            price: Money(amount: 4.50, currencyCode: "USD"),
            date: Self.now
        )
        let content = tile(for: .latestSip(record: record))

        XCTAssertNotNil(content.trailing)
        XCTAssertTrue(content.trailing?.isNumeric == true)
    }

    /// Aggregate "share-style" kinds (drink / city / placeType /
    /// timeOfDay) keep the percentage in the secondary line and
    /// don't carry a trailing — adding one would put two
    /// percentages on the same row and break the rhythm.
    func test_shareKinds_haveNoTrailing() {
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
            )
        ]

        for insight in cases {
            let content = tile(for: insight)
            XCTAssertNil(
                content.trailing,
                "\(insight.kind) must not carry a trailing value — share already lives in secondary"
            )
            XCTAssertNotNil(
                content.secondary,
                "\(insight.kind) must surface the share line in secondary"
            )
        }
    }

    /// `currentStreak` keeps the day-count headline + "longest
    /// ever" or "personal best" secondary, and never carries a
    /// trailing — the "X days in a row" line is already the only
    /// number that matters.
    func test_currentStreak_neverHasTrailing_secondaryReflectsRun() {
        // Active < longest → "longest ever" secondary.
        let active = tile(for: .currentStreak(
            activeDays: 5,
            longestEverDays: 12,
            cupsByDayLast14: Array(repeating: 0, count: 14)
        ))
        XCTAssertNil(active.trailing)
        XCTAssertNotNil(active.secondary, "secondary should carry the 'longest ever' contrast")

        // Active == longest → "personal best" secondary.
        let pb = tile(for: .currentStreak(
            activeDays: 12,
            longestEverDays: 12,
            cupsByDayLast14: Array(repeating: 1, count: 14)
        ))
        XCTAssertNil(pb.trailing)
        XCTAssertNotNil(pb.secondary, "personal-best run must still carry a secondary motivator")

        // Zero-day broken streak → secondary collapses.
        let broken = tile(for: .currentStreak(
            activeDays: 0,
            longestEverDays: 0,
            cupsByDayLast14: Array(repeating: 0, count: 14)
        ))
        XCTAssertNil(broken.trailing)
        XCTAssertNil(broken.secondary, "broken / zero streak collapses to single-line tile")
    }
}

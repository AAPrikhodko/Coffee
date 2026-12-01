import XCTest
@testable import Coffee

@MainActor
final class ChartsOrphanDisplayTests: XCTestCase {

    func test_unknownDrinkTypeID_showsUnknownDrink_notRawID() {
        let resolver = ChartsFilterDisplayResolver.live(
            appCatalogs: AppCatalogs(drinkTypes: [], drinkSizes: [], placeTypes: []),
            customDrinkTypes: [],
            locale: Locale(identifier: "en_US")
        )
        let orphan = "3EFC7EA8-ECA4-41BD-BD01-00DF874E37F7"
        let display = resolver.display(ChartsFilter(kind: .drinkType, value: orphan))
        XCTAssertEqual(display.title, "Unknown drink")
        XCTAssertFalse(display.accessibilityLabel.contains(orphan))
    }

    func test_uniqueTitles_numbersRepeats() {
        XCTAssertEqual(
            ChartsBarChart.uniqueTitles(["Latte", "Unknown drink", "Unknown drink", "Unknown drink"]),
            ["Latte", "Unknown drink", "Unknown drink 2", "Unknown drink 3"]
        )
    }

    func test_uniqueTitles_keepsDistinctTitles() {
        XCTAssertEqual(ChartsBarChart.uniqueTitles(["A", "B"]), ["A", "B"])
    }

    func test_emptyStatsHaveNoChart() {
        XCTAssertFalse(ChartsHeroCard.hasChart(.empty(baseCurrencyCode: "EUR", measure: .cups, groupBy: .drinkType)))
    }
}

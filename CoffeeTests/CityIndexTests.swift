import XCTest
@testable import Coffee

/// C132 — one city per place across every stats surface, whatever
/// language each record's `cityName` was stored in.
final class CityIndexTests: XCTestCase {

    private static let now = Date(timeIntervalSince1970: 1_780_000_000)

    private static let paris = Location.Coordinates(latitude: 48.8566, longitude: 2.3522)
    private static let parisNorth = Location.Coordinates(latitude: 48.8900, longitude: 2.3400)
    private static let berlin = Location.Coordinates(latitude: 52.5200, longitude: 13.4050)
    private static let hamburg = Location.Coordinates(latitude: 53.5511, longitude: 9.9937)
    private static let londonGB = Location.Coordinates(latitude: 51.5072, longitude: -0.1276)
    private static let londonCA = Location.Coordinates(latitude: 42.9849, longitude: -81.2453)

    private func record(
        city: String?,
        country: String?,
        at coordinates: Location.Coordinates,
        daysAgo: Double = 1
    ) -> Record {
        Record.fixture(
            date: Self.now.addingTimeInterval(-daysAgo * 86_400),
            place: Location.Place(
                coordinates: coordinates,
                address: "Somewhere",
                cityName: city,
                countryCode: country,
                placeTypeID: "cafe"
            )
        )
    }

    /// The screenshot that started C132: Paris ×8 next to Париж ×1.
    private func mixedLanguageRecords() -> [Record] {
        var records = (0..<8).map { record(city: "Paris", country: "FR", at: Self.paris, daysAgo: Double($0 + 2)) }
        records.append(record(city: "Париж", country: "FR", at: Self.parisNorth, daysAgo: 1))
        records += (0..<3).map { record(city: "Berlin", country: "DE", at: Self.berlin, daysAgo: Double($0 + 20)) }
        records.append(record(city: "Гамбург", country: "DE", at: Self.hamburg, daysAgo: 30))
        return records
    }

    // MARK: - CityIndex

    func test_spellingsOfOneCity_merge() {
        let index = CityIndex.build(records: mixedLanguageRecords(), now: Self.now)
        XCTAssertEqual(index.cities.map(\.name), ["Paris", "Berlin", "Гамбург"])
        XCTAssertEqual(index.cities.map(\.cupsCount), [9, 3, 1])
    }

    func test_namesakesInDifferentCountries_stayApart() {
        let index = CityIndex.build(records: [
            record(city: "London", country: "GB", at: Self.londonGB),
            record(city: "London", country: "CA", at: Self.londonCA)
        ], now: Self.now)
        XCTAssertEqual(index.cities.count, 2)
        XCTAssertEqual(Set(index.cities.map(\.countryCode)), ["GB", "CA"])
    }

    func test_everyRecordMapsToItsCity_unnamedFarAwayToNone() {
        let paris = record(city: "Paris", country: "FR", at: Self.paris)
        let unnamedNear = record(city: nil, country: "FR", at: Self.parisNorth)
        let unnamedFar = record(city: nil, country: "DE", at: Self.berlin)
        let index = CityIndex.build(records: [paris, unnamedNear, unnamedFar], now: Self.now)
        let id = index.cityID(forRecordID: paris.id)
        XCTAssertNotNil(id)
        XCTAssertEqual(index.cityID(forRecordID: unnamedNear.id), id)
        XCTAssertNil(index.cityID(forRecordID: unnamedFar.id))
    }

    func test_futureRecords_ignored() {
        let index = CityIndex.build(records: [
            record(city: "Paris", country: "FR", at: Self.paris, daysAgo: -1)
        ], now: Self.now)
        XCTAssertTrue(index.cities.isEmpty)
    }

    func test_anchor_isNewestRecordPoint() {
        let index = CityIndex.build(records: mixedLanguageRecords(), now: Self.now)
        let paris = index.cities[0]
        XCTAssertEqual(index.anchor(forCityID: paris.id), Self.parisNorth)
    }

    func test_resolveCityFilterValue() {
        let index = CityIndex.build(records: mixedLanguageRecords(), now: Self.now)
        let parisID = index.cities[0].id
        XCTAssertEqual(index.resolveCityFilterValue(parisID), parisID)
        // Filters saved before C132 hold the raw name, in either language.
        XCTAssertEqual(index.resolveCityFilterValue("Париж"), parisID)
        XCTAssertEqual(index.resolveCityFilterValue("paris"), parisID)
        // An id minted while another spelling led.
        XCTAssertEqual(index.resolveCityFilterValue("FR:париж"), parisID)
        XCTAssertNil(index.resolveCityFilterValue("DE:париж"))
        XCTAssertNil(index.resolveCityFilterValue("Tokyo"))
    }

    // MARK: - Surfaces

    func test_geoMapStats_countsMergedCities() {
        let stats = GeoMapStats.compute(records: mixedLanguageRecords(), now: Self.now)
        XCTAssertEqual(stats.uniqueCities, 3)
        XCTAssertEqual(stats.favoriteCity, .init(cityName: "Paris", cupsCount: 9))
    }

    func test_topLists_mergeAndRenameWithoutReordering() {
        let lists = GeoMapTopLists.compute(records: mixedLanguageRecords(), now: Self.now)
        XCTAssertEqual(lists.topCities.map(\.cityName), ["Paris", "Berlin", "Гамбург"])
        XCTAssertEqual(lists.topCities.map(\.cups), [9, 3, 1])

        let renamed = lists.renamingCities([
            lists.topCities[0].cityID: "Париж",
            lists.topCities[1].cityID: "Берлин"
        ])
        XCTAssertEqual(renamed.topCities.map(\.cityName), ["Париж", "Берлин", "Гамбург"])
        XCTAssertEqual(renamed.topCities.map(\.cityID), lists.topCities.map(\.cityID))
    }

    func test_chartsGroupByCity_oneBucketPerCity_filterByRawName() {
        let records = mixedLanguageRecords()
        let registered = Self.now.addingTimeInterval(-365 * 86_400)
        let stats = ChartsStats.compute(
            records: records,
            period: .allTime,
            registeredAt: registered,
            now: Self.now,
            activeFilters: [ChartsFilter(kind: .country, value: "FR")],
            measure: .cups,
            groupBy: .city,
            baseCurrencyCode: "USD",
            fxSnapshot: nil,
            resolver: ChartsResolver { _ in nil }
        )
        XCTAssertEqual(stats.items.count, 1)
        XCTAssertEqual(stats.items.first?.recordCount, 9)

        let sheet = ChartsRecordsQuery.recordsForSheet(
            all: records,
            period: .allTime,
            registeredAt: registered,
            now: Self.now,
            calendar: .current,
            activeFilters: [ChartsFilter(kind: .city, value: "Париж")],
            selection: nil
        )
        XCTAssertEqual(sheet.count, 9)
    }

    func test_homeFavouriteCity_mergesAndRenames() {
        let records = mixedLanguageRecords()
        guard case let .favouriteCity(city, country, count, _, runnerUp, _, other) =
                HomeInsightEvaluator.favouriteCity(records: records, now: Self.now) else {
            return XCTFail("favouriteCity not produced")
        }
        XCTAssertEqual(city, "Paris")
        XCTAssertEqual(country, "FR")
        XCTAssertEqual(count, 9)
        XCTAssertEqual(runnerUp, "Berlin")
        XCTAssertEqual(other, 1)

        let insight = HomeInsightEvaluator.favouriteCity(records: records, now: Self.now)?
            .renamingCities(["Paris": "Париж", "Berlin": "Берлин"])
        guard case let .favouriteCity(renamed, _, _, _, renamedRunnerUp, _, _) = insight else {
            return XCTFail("favouriteCity not produced")
        }
        XCTAssertEqual(renamed, "Париж")
        XCTAssertEqual(renamedRunnerUp, "Берлин")
    }

    // MARK: - CityNameDirectory

    private struct StubLocalizer: CityNameLocalizing {
        let names: [String: String]
        func name(forCityID id: String, at coordinates: Location.Coordinates) async -> String? {
            names[id]
        }
    }

    @MainActor
    func test_directory_fillsNamesAndFallsBackToStoredSpelling() async {
        let index = CityIndex.build(records: mixedLanguageRecords(), now: Self.now)
        let paris = index.cities[0]
        let berlin = index.cities[1]
        let directory = CityNameDirectory(localizer: StubLocalizer(names: [paris.id: "Париж"]))

        XCTAssertEqual(directory.name(for: paris), "Paris")
        directory.localize(index)
        let start = Date()
        while directory.names[paris.id] == nil, Date().timeIntervalSince(start) < 1 {
            await Task.yield()
        }
        XCTAssertEqual(directory.name(for: paris), "Париж")
        XCTAssertEqual(directory.name(for: berlin), "Berlin")
    }
}

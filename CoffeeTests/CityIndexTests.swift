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
    private static let moscowPasternaka = Location.Coordinates(latitude: 55.6460, longitude: 37.3690)
    private static let rasskazovka = Location.Coordinates(latitude: 55.6330, longitude: 37.3330)
    private static let lapshinka = Location.Coordinates(latitude: 55.6290, longitude: 37.2950)

    /// What the geocoder answers in Russian for each spelling group.
    private static let russianNames: [String: String] = [
        "FR:paris": "Париж",
        "FR:париж": "Париж",
        "DE:berlin": "Берлин",
        "DE:гамбург": "Гамбург"
    ]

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

    private func build(_ records: [Record], names: [String: String] = russianNames) -> CityIndex {
        CityIndex.build(records: records, now: Self.now, localizedNames: names)
    }

    // MARK: - CityIndex

    func test_spellingsTheGeocoderNamesAlike_merge_andTakeItsName() {
        let index = build(mixedLanguageRecords())
        XCTAssertEqual(index.cities.map(\.name), ["Париж", "Берлин", "Гамбург"])
        XCTAssertEqual(index.cities.map(\.cupsCount), [9, 3, 1])
        XCTAssertEqual(index.cities[0].id, "FR:paris", "id follows the biggest spelling group")
    }

    func test_withoutGeocodedNames_spellingsStayApart() {
        let index = build(mixedLanguageRecords(), names: [:])
        XCTAssertEqual(index.cities.map(\.name), ["Paris", "Berlin", "Гамбург", "Париж"])
    }

    func test_neighbouringVillages_stayApart_unlessGeocoderSaysSameCity() {
        let records = [
            record(city: "Moscow", country: "RU", at: Self.moscowPasternaka),
            record(city: "деревня Рассказовка", country: "RU", at: Self.rasskazovka),
            record(city: "деревня Лапшинка", country: "RU", at: Self.lapshinka)
        ]
        let apart = build(records, names: [
            "RU:moscow": "Москва",
            "RU:деревня рассказовка": "деревня Рассказовка",
            "RU:деревня лапшинка": "деревня Лапшинка"
        ])
        XCTAssertEqual(apart.cities.count, 3)
        XCTAssertEqual(Set(apart.cities.map(\.name)), ["Москва", "деревня Рассказовка", "деревня Лапшинка"])

        let rasskazovkaInMoscow = build(records, names: [
            "RU:moscow": "Москва",
            "RU:деревня рассказовка": "Москва",
            "RU:деревня лапшинка": "деревня Лапшинка"
        ])
        XCTAssertEqual(rasskazovkaInMoscow.cities.count, 2)
        XCTAssertEqual(rasskazovkaInMoscow.cities.first { $0.name == "Москва" }?.cupsCount, 2)
    }

    func test_namesakesInDifferentCountries_stayApart() {
        let index = build([
            record(city: "London", country: "GB", at: Self.londonGB),
            record(city: "London", country: "CA", at: Self.londonCA)
        ], names: ["GB:london": "London", "CA:london": "London"])
        XCTAssertEqual(index.cities.count, 2)
        XCTAssertEqual(Set(index.cities.map(\.countryCode)), ["GB", "CA"])
    }

    func test_unnamedRecords_belongToNoCity() {
        let paris = record(city: "Paris", country: "FR", at: Self.paris)
        let unnamed = record(city: nil, country: "FR", at: Self.parisNorth)
        let index = build([paris, unnamed])
        XCTAssertNotNil(index.cityID(forRecordID: paris.id))
        XCTAssertNil(index.cityID(forRecordID: unnamed.id))
    }

    func test_futureRecords_ignored() {
        let index = build([record(city: "Paris", country: "FR", at: Self.paris, daysAgo: -1)])
        XCTAssertTrue(index.cities.isEmpty)
        XCTAssertTrue(index.nameGroups.isEmpty)
    }

    func test_nameGroups_onePerSpelling_anchoredAtNewestRecord() {
        let index = build(mixedLanguageRecords())
        XCTAssertEqual(index.nameGroups.map(\.key), ["DE:berlin", "DE:гамбург", "FR:paris", "FR:париж"])
        XCTAssertEqual(index.nameGroups.first { $0.key == "FR:paris" }?.anchor, Self.paris)
    }

    func test_resolveCityFilterValue() {
        let index = build(mixedLanguageRecords())
        let parisID = index.cities[0].id
        XCTAssertEqual(index.resolveCityFilterValue(parisID), parisID)
        // Filters saved before C132 hold the raw name, in either language.
        XCTAssertEqual(index.resolveCityFilterValue("Париж"), parisID)
        XCTAssertEqual(index.resolveCityFilterValue("paris"), parisID)
        // An id of a group that has since merged into another.
        XCTAssertEqual(index.resolveCityFilterValue("FR:париж"), parisID)
        XCTAssertNil(index.resolveCityFilterValue("DE:париж"))
        XCTAssertNil(index.resolveCityFilterValue("Tokyo"))
    }

    // MARK: - Surfaces

    func test_geoMapStats_countsMergedCities() {
        let stats = GeoMapStats.compute(records: mixedLanguageRecords(), now: Self.now, cityIndex: build(mixedLanguageRecords()))
        XCTAssertEqual(stats.uniqueCities, 3)
        XCTAssertEqual(stats.favoriteCity, .init(cityName: "Париж", cupsCount: 9))
    }

    func test_topLists_useMergedCities() {
        let records = mixedLanguageRecords()
        let lists = GeoMapTopLists.compute(records: records, now: Self.now, cityIndex: build(records))
        XCTAssertEqual(lists.topCities.map(\.cityName), ["Париж", "Берлин", "Гамбург"])
        XCTAssertEqual(lists.topCities.map(\.cups), [9, 3, 1])
    }

    func test_chartsGroupByCity_oneBucketPerCity_filterByRawName() {
        let records = mixedLanguageRecords()
        let index = build(records)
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
            resolver: ChartsResolver { _ in nil },
            cityIndex: index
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
            selection: nil,
            cityIndex: index
        )
        XCTAssertEqual(sheet.count, 9)
    }

    func test_homeFavouriteCity_usesMergedCities() {
        let records = mixedLanguageRecords()
        guard case let .favouriteCity(city, country, count, _, runnerUp, _, other, _) =
                HomeInsightEvaluator.favouriteCity(records: records, now: Self.now, cityIndex: build(records)) else {
            return XCTFail("favouriteCity not produced")
        }
        XCTAssertEqual(city, "Париж")
        XCTAssertEqual(country, "FR")
        XCTAssertEqual(count, 9)
        XCTAssertEqual(runnerUp, "Берлин")
        XCTAssertEqual(other, 1)
    }

    // MARK: - CityNameDirectory

    private struct StubLocalizer: CityNameLocalizing {
        let names: [String: String]
        func name(forCityID id: String, at coordinates: Location.Coordinates) async -> String? {
            names[id]
        }
    }

    @MainActor
    func test_directory_namesGroups_thenSubscribersRebuildIntoOneCity() async {
        let records = mixedLanguageRecords()
        let directory = CityNameDirectory(localizer: StubLocalizer(names: Self.russianNames))
        var notifications = 0
        directory.onChange { notifications += 1 }

        directory.localize(build(records, names: directory.names))
        let start = Date()
        while directory.names.count < Self.russianNames.count, Date().timeIntervalSince(start) < 1 {
            await Task.yield()
        }
        XCTAssertEqual(directory.names, Self.russianNames)
        XCTAssertEqual(notifications, 1, "four names fit in one batch")
        XCTAssertEqual(build(records, names: directory.names).cities.count, 3)
    }
}

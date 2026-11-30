import XCTest
@testable import Coffee

final class GeoMapCityAggregateTests: XCTestCase {

    private static let now = Date(timeIntervalSince1970: 1_780_000_000)

    private static let moscow = Location.Coordinates(latitude: 55.7558, longitude: 37.6173)
    private static let nearMoscow = Location.Coordinates(latitude: 55.7600, longitude: 37.6300)
    private static let khimki = Location.Coordinates(latitude: 55.8970, longitude: 37.4297)
    private static let spb = Location.Coordinates(latitude: 59.9343, longitude: 30.3351)
    private static let tbilisi = Location.Coordinates(latitude: 41.7151, longitude: 44.8271)
    private static let vake = Location.Coordinates(latitude: 41.7098, longitude: 44.7590)

    private func record(
        city: String?,
        country: String? = "RU",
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

    private func compute(_ records: [Record], country: String = "RU") -> GeoMapCitySummary {
        GeoMapCityAggregate.compute(records: records, countryCode: country, now: Self.now)
    }

    // MARK: - Basics

    func test_empty() {
        XCTAssertEqual(compute([]), .empty(countryCode: "RU"))
    }

    func test_groupsSameCity() {
        let summary = compute([
            record(city: "Москва", at: Self.moscow),
            record(city: "Москва", at: Self.moscow),
            record(city: "Санкт-Петербург", at: Self.spb)
        ])
        XCTAssertEqual(summary.cities.map(\.name), ["Москва", "Санкт-Петербург"])
        XCTAssertEqual(summary.cities.map(\.cupsCount), [2, 1])
        XCTAssertEqual(summary.cupsCount, 3)
    }

    func test_ignoresOtherCountriesAndFutureRecords() {
        let summary = compute([
            record(city: "Москва", at: Self.moscow),
            record(city: "Tbilisi", country: "GE", at: Self.tbilisi),
            record(city: "Москва", at: Self.moscow, daysAgo: -1)
        ])
        XCTAssertEqual(summary.cupsCount, 1)
        XCTAssertEqual(summary.cities.count, 1)
    }

    func test_countryCodeIsCaseInsensitive() {
        let summary = compute([record(city: "Москва", at: Self.moscow)], country: "ru")
        XCTAssertEqual(summary.countryCode, "RU")
        XCTAssertEqual(summary.cities.count, 1)
    }

    // MARK: - Merging

    func test_mergesLanguageVariants_mostUsedSpellingWins() {
        let summary = compute([
            record(city: "Moscow", at: Self.moscow),
            record(city: "Москва", at: Self.moscow),
            record(city: "Москва", at: Self.moscow)
        ])
        XCTAssertEqual(summary.cities.count, 1)
        XCTAssertEqual(summary.cities.first?.name, "Москва")
        XCTAssertEqual(summary.cities.first?.cupsCount, 3)
    }

    func test_normalisesCaseDiacriticsAndYo() {
        let summary = compute([
            record(city: "Орёл", at: Self.spb),
            record(city: "орел ", at: Self.spb)
        ])
        XCTAssertEqual(summary.cities.count, 1)
    }

    func test_mergesDistrictIntoCity() {
        let summary = compute([
            record(city: "Tbilisi", country: "GE", at: Self.tbilisi),
            record(city: "Tbilisi", country: "GE", at: Self.tbilisi),
            record(city: "Vake", country: "GE", at: Self.vake)
        ], country: "GE")
        XCTAssertEqual(summary.cities.map(\.name), ["Tbilisi"])
        XCTAssertEqual(summary.cities.first?.cupsCount, 3)
    }

    func test_keepsSuburbOutsideRadiusSeparate() {
        // Khimki centre is ~19 km from Moscow centre.
        let summary = compute([
            record(city: "Москва", at: Self.moscow),
            record(city: "Химки", at: Self.khimki)
        ])
        XCTAssertEqual(summary.cities.count, 2)
    }

    func test_splitsFarApartNamesakes() {
        let summary = compute([
            record(city: "Troitsk", at: Self.moscow),
            record(city: "Troitsk", at: Self.spb)
        ])
        XCTAssertEqual(summary.cities.count, 2)
        XCTAssertEqual(Set(summary.cities.map(\.id)).count, 2, "namesakes need distinct ids")
    }

    // MARK: - Unnamed records

    func test_unnamedRecordJoinsNearbyCity() {
        let summary = compute([
            record(city: "Москва", at: Self.moscow),
            record(city: nil, at: Self.moscow)
        ])
        XCTAssertEqual(summary.cities.first?.cupsCount, 2)
        XCTAssertEqual(summary.unassignedCount, 0)
    }

    func test_unnamedRecordFarAwayIsUnassigned() {
        let summary = compute([
            record(city: "Москва", at: Self.moscow),
            record(city: "  ", at: Self.spb)
        ])
        XCTAssertEqual(summary.cities.first?.cupsCount, 1)
        XCTAssertEqual(summary.unassignedCount, 1)
        XCTAssertEqual(summary.cupsCount, 2)
    }

    // MARK: - City fields

    func test_cityFields() {
        let older = record(city: "Москва", at: Self.moscow, daysAgo: 10)
        let newer = record(city: "Москва", at: Self.moscow, daysAgo: 2)
        let city = compute([older, newer]).cities[0]

        XCTAssertEqual(city.id, "RU:москва")
        XCTAssertEqual(city.recordIDs, [newer.id, older.id])
        XCTAssertEqual(city.firstVisit, older.date)
        XCTAssertEqual(city.lastVisit, newer.date)
        XCTAssertEqual(city.coordinates.latitude, Self.moscow.latitude, accuracy: 0.0001)
    }

    func test_tiesSortByName() {
        let summary = compute([
            record(city: "Санкт-Петербург", at: Self.spb),
            record(city: "Москва", at: Self.moscow)
        ])
        XCTAssertEqual(summary.cities.map(\.name), ["Москва", "Санкт-Петербург"])
    }

    func test_idStableWhenRecordsAdded() {
        let first = compute([record(city: "Москва", at: Self.moscow)]).cities[0].id
        let second = compute([
            record(city: "Москва", at: Self.moscow),
            record(city: "Москва", at: Self.nearMoscow, daysAgo: 0.5)
        ]).cities.first { $0.name == "Москва" }?.id
        XCTAssertEqual(first, second)
    }

    // MARK: - Home country

    func test_homeCountry_prefersProfile() {
        let code = HomeCountryResolver.resolve(
            profileCountryCode: "ge",
            records: [record(city: "Москва", at: Self.moscow)],
            regionCode: "US"
        )
        XCTAssertEqual(code, "GE")
    }

    func test_homeCountry_fallsBackToMostRecordedCountry() {
        let code = HomeCountryResolver.resolve(
            profileCountryCode: "",
            records: [
                record(city: "Москва", at: Self.moscow),
                record(city: "Tbilisi", country: "GE", at: Self.tbilisi),
                record(city: "Tbilisi", country: "GE", at: Self.tbilisi)
            ],
            regionCode: "US"
        )
        XCTAssertEqual(code, "GE")
    }

    func test_homeCountry_fallsBackToRegion() {
        XCTAssertEqual(HomeCountryResolver.resolve(profileCountryCode: nil, records: [], regionCode: "us"), "US")
        XCTAssertNil(HomeCountryResolver.resolve(profileCountryCode: "X", records: [], regionCode: "001"))
    }
}

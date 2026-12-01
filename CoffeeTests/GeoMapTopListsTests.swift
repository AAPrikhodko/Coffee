import XCTest
@testable import Coffee

/// Unit tests for `GeoMapTopLists.compute(records:now:limit:)` (C64).
///
/// Coverage
/// --------
///
/// - Empty input → empty seed.
/// - Single record fills both leaderboards.
/// - Cities with the same name in different countries are kept
///   distinct (London UK vs London ON).
/// - Records without a `cityName` join a named city within the merge
///   radius (C132) and still count toward `topCountries`.
/// - Records without a `countryCode` are dropped from
///   `topCountries` but still counted toward `topCities` (with
///   `countryCode == nil`).
/// - Future-dated records are defensively ignored.
/// - Ties go to the most recent visit, then alphabetic ascending.
/// - Limit caps both leaderboards independently.
/// - Country code is normalised to uppercase canonical form.
final class GeoMapTopListsTests: XCTestCase {

    // MARK: - Helpers

    /// Pinned reference instant: 2026-05-08T12:00:00Z (mirrors
    /// `GeoMapStatsTests.now` so test fixtures share a clock).
    private static let now = Date(timeIntervalSince1970: 1_778_414_400)

    private func place(
        cityName: String? = "London",
        countryCode: String? = "GB"
    ) -> Location.Place {
        Location.Place(
            coordinates: Location.Coordinates(latitude: 51.5, longitude: -0.1),
            address: "Some address",
            cityName: cityName,
            countryCode: countryCode,
            placeTypeID: "cafe"
        )
    }

    private func record(
        place: Location.Place,
        date: Date = GeoMapTopListsTests.now
    ) -> Record {
        Record.fixture(date: date, place: place)
    }

    // MARK: - Empty / boundary

    func test_compute_empty_returnsEmpty() {
        let lists = GeoMapTopLists.compute(records: [], now: Self.now)
        XCTAssertEqual(lists, .empty)
        XCTAssertTrue(lists.topCities.isEmpty)
        XCTAssertTrue(lists.topCountries.isEmpty)
    }

    func test_emptySeed_matchesComputedEmpty() {
        XCTAssertEqual(
            GeoMapTopLists.empty,
            GeoMapTopLists.compute(records: [], now: Self.now)
        )
    }

    // MARK: - Single record

    func test_compute_singleRecord_fillsBothLeaderboards() {
        let lists = GeoMapTopLists.compute(
            records: [record(place: place(cityName: "London", countryCode: "GB"))],
            now: Self.now
        )
        XCTAssertEqual(lists.topCities.count, 1)
        XCTAssertEqual(lists.topCities[0].cityName, "London")
        XCTAssertEqual(lists.topCities[0].countryCode, "GB")
        XCTAssertEqual(lists.topCities[0].cups, 1)

        XCTAssertEqual(lists.topCountries.count, 1)
        XCTAssertEqual(lists.topCountries[0].iso, "GB")
        XCTAssertEqual(lists.topCountries[0].cups, 1)
    }

    // MARK: - City semantics

    func test_compute_sameCityInDifferentCountries_areDistinctRows() {
        // Two "London"s — one in UK (3 records), one in Canada
        // (1 record). Different (cityName, countryCode) pairs,
        // distinct leaderboard rows. Sorted by cups desc.
        let lists = GeoMapTopLists.compute(
            records: [
                record(place: place(cityName: "London", countryCode: "GB")),
                record(place: place(cityName: "London", countryCode: "GB")),
                record(place: place(cityName: "London", countryCode: "GB")),
                record(place: place(cityName: "London", countryCode: "CA"))
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCities.count, 2)
        XCTAssertEqual(lists.topCities[0].cityName, "London")
        XCTAssertEqual(lists.topCities[0].countryCode, "GB")
        XCTAssertEqual(lists.topCities[0].cups, 3)
        XCTAssertEqual(lists.topCities[1].cityName, "London")
        XCTAssertEqual(lists.topCities[1].countryCode, "CA")
        XCTAssertEqual(lists.topCities[1].cups, 1)
    }

    func test_compute_blankCity_joinsNearbyCity_andCountsInCountries() {
        // C132: unnamed records within the merge radius belong to the
        // nearest named city (all three share one point here).
        let lists = GeoMapTopLists.compute(
            records: [
                record(place: place(cityName: nil, countryCode: "FR")),
                record(place: place(cityName: "  ", countryCode: "FR")),
                record(place: place(cityName: "Paris", countryCode: "FR"))
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCities.count, 1)
        XCTAssertEqual(lists.topCities[0].cityName, "Paris")
        XCTAssertEqual(lists.topCities[0].cups, 3)

        XCTAssertEqual(lists.topCountries.count, 1)
        XCTAssertEqual(lists.topCountries[0].iso, "FR")
        XCTAssertEqual(lists.topCountries[0].cups, 3)
    }

    func test_compute_blankCountryCode_isDroppedFromCountriesList_butCityKept() {
        // City known but countryCode missing — appears in topCities
        // with `countryCode = nil`, no-op for topCountries.
        let lists = GeoMapTopLists.compute(
            records: [
                record(place: place(cityName: "Anytown", countryCode: nil)),
                record(place: place(cityName: "Anytown", countryCode: "  "))
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCities.count, 1)
        XCTAssertEqual(lists.topCities[0].cityName, "Anytown")
        XCTAssertNil(lists.topCities[0].countryCode)
        XCTAssertEqual(lists.topCities[0].cups, 2)

        XCTAssertTrue(lists.topCountries.isEmpty)
    }

    // MARK: - Country code normalisation

    func test_compute_lowercaseISO_isUppercased() {
        // `Place.init` uppercases on the write side, but we still
        // pin the contract so a defensive lowercase path doesn't
        // fork the leaderboard (`gb` and `GB` collapse to one row).
        let lists = GeoMapTopLists.compute(
            records: [
                record(place: place(cityName: "London", countryCode: "gb")),
                record(place: place(cityName: "London", countryCode: "GB"))
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCountries.count, 1)
        XCTAssertEqual(lists.topCountries[0].iso, "GB")
        XCTAssertEqual(lists.topCountries[0].cups, 2)
    }

    // MARK: - Tie-breaking

    func test_compute_tieBreakAlphabeticAscending_forCities() {
        // Two cities tied at 1 cup each — ascending alphabetic
        // tie-break: "Berlin" before "Paris".
        let lists = GeoMapTopLists.compute(
            records: [
                record(place: place(cityName: "Paris",  countryCode: "FR")),
                record(place: place(cityName: "Berlin", countryCode: "DE"))
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCities.map(\.cityName), ["Berlin", "Paris"])
    }

    func test_compute_tieBreakAlphabeticAscending_forCountries() {
        let lists = GeoMapTopLists.compute(
            records: [
                record(place: place(cityName: "Tokyo", countryCode: "JP")),
                record(place: place(cityName: "Berlin", countryCode: "DE"))
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCountries.map(\.iso), ["DE", "JP"])
    }

    func test_compute_tieBreak_mostRecentVisitFirst_forCountries() {
        // Madagascar sorts first alphabetically, but Russia was
        // visited more recently.
        let lists = GeoMapTopLists.compute(
            records: [
                record(place: place(cityName: "Antananarivo", countryCode: "MG"),
                       date: Self.now.addingTimeInterval(-86_400)),
                record(place: place(cityName: "Moscow", countryCode: "RU"))
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCountries.map(\.iso), ["RU", "MG"])
        XCTAssertEqual(lists.topCities.map(\.cityName), ["Moscow", "Antananarivo"])
    }

    func test_compute_moreCups_beatsMoreRecent() {
        let lists = GeoMapTopLists.compute(
            records: [
                record(place: place(cityName: "Antananarivo", countryCode: "MG"),
                       date: Self.now.addingTimeInterval(-86_400)),
                record(place: place(cityName: "Antananarivo", countryCode: "MG"),
                       date: Self.now.addingTimeInterval(-86_400)),
                record(place: place(cityName: "Moscow", countryCode: "RU"))
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCountries.map(\.iso), ["MG", "RU"])
    }

    // MARK: - Future-date defence

    func test_compute_futureDatedRecords_areIgnored() {
        let lists = GeoMapTopLists.compute(
            records: [
                record(
                    place: place(cityName: "London", countryCode: "GB"),
                    date: Self.now
                ),
                record(
                    place: place(cityName: "Tokyo", countryCode: "JP"),
                    date: Self.now.addingTimeInterval(1)
                )
            ],
            now: Self.now
        )
        XCTAssertEqual(lists.topCities.map(\.cityName), ["London"])
        XCTAssertEqual(lists.topCountries.map(\.iso), ["GB"])
    }

    // MARK: - Limit

    func test_compute_limit_capsBothLeaderboardsIndependently() {
        // 7 distinct (city, country) pairs with progressively
        // higher cup counts. With `limit = 3`, only the top 3
        // survive — verified for both lists.
        var records: [Record] = []
        let cities: [(String, String, Int)] = [
            ("Aaa", "FR", 1),
            ("Bbb", "DE", 2),
            ("Ccc", "IT", 3),
            ("Ddd", "ES", 4),
            ("Eee", "GB", 5),
            ("Fff", "JP", 6),
            ("Ggg", "US", 7)
        ]
        for (city, country, cups) in cities {
            for _ in 0..<cups {
                records.append(
                    record(place: place(cityName: city, countryCode: country))
                )
            }
        }

        let lists = GeoMapTopLists.compute(records: records, now: Self.now, limit: 3)
        XCTAssertEqual(lists.topCities.map(\.cityName), ["Ggg", "Fff", "Eee"])
        XCTAssertEqual(lists.topCountries.map(\.iso),  ["US",  "JP",  "GB"])
    }

    func test_compute_limitZero_disablesCap() {
        // Sanity: passing 0 (or negative) should not truncate —
        // useful for callers that want the full ranked list (e.g.
        // a future "view all top-N" sheet).
        var records: [Record] = []
        for index in 0..<10 {
            records.append(
                record(
                    place: place(
                        cityName: "City\(index)",
                        countryCode: "C\(index)"
                    )
                )
            )
        }
        let lists = GeoMapTopLists.compute(records: records, now: Self.now, limit: 0)
        XCTAssertEqual(lists.topCities.count, 10)
        XCTAssertEqual(lists.topCountries.count, 10)
    }
}

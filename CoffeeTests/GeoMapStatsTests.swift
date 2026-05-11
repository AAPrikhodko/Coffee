import XCTest
@testable import Coffee

final class GeoMapStatsTests: XCTestCase {

    // MARK: - Helpers

    /// Pinned reference instant: 2026-05-08T12:00:00Z. Records dated
    /// after this are treated as "future" by `GeoMapStats.compute`.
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
        date: Date = GeoMapStatsTests.now
    ) -> Record {
        Record.fixture(date: date, place: place)
    }

    // MARK: - Empty / boundary

    func test_compute_empty_returnsAllZeros() {
        let stats = GeoMapStats.compute(records: [], now: Self.now)
        XCTAssertEqual(stats.totalCups, 0)
        XCTAssertEqual(stats.uniqueCities, 0)
        XCTAssertEqual(stats.uniqueCountries, 0)
        XCTAssertNil(stats.favoriteCity)
    }

    func test_empty_seedMatchesComputedEmpty() {
        XCTAssertEqual(
            GeoMapStats.empty,
            GeoMapStats.compute(records: [], now: Self.now)
        )
    }

    // MARK: - Counters

    func test_compute_singleRecord_singleCityAndCountry() {
        let stats = GeoMapStats.compute(
            records: [record(place: place(cityName: "London", countryCode: "GB"))],
            now: Self.now
        )
        XCTAssertEqual(stats.totalCups, 1)
        XCTAssertEqual(stats.uniqueCities, 1)
        XCTAssertEqual(stats.uniqueCountries, 1)
        XCTAssertEqual(stats.favoriteCity, .init(cityName: "London", cupsCount: 1))
    }

    func test_compute_distinctCountriesViaCountryCode_caseInsensitive() {
        // Place.init already uppercases countryCode on write; this
        // test pins the contract for downstream readers — distinct
        // counts use the canonical uppercase form, so a misformed
        // `"gb"` (defensive lowercase) and `"GB"` collapse to one.
        let stats = GeoMapStats.compute(
            records: [
                record(place: place(cityName: "London", countryCode: "gb")),
                record(place: place(cityName: "London", countryCode: "GB"))
            ],
            now: Self.now
        )
        XCTAssertEqual(stats.uniqueCountries, 1)
    }

    func test_compute_blankCity_isExcluded() {
        let stats = GeoMapStats.compute(
            records: [
                record(place: place(cityName: "   ", countryCode: "GB")),
                record(place: place(cityName: nil,   countryCode: "GB"))
            ],
            now: Self.now
        )
        XCTAssertEqual(stats.totalCups, 2)
        XCTAssertEqual(stats.uniqueCities, 0)
        XCTAssertEqual(stats.uniqueCountries, 1)
        XCTAssertNil(stats.favoriteCity)
    }

    func test_compute_blankCountryCode_isExcluded() {
        let stats = GeoMapStats.compute(
            records: [
                record(place: place(cityName: "Paris", countryCode: nil)),
                record(place: place(cityName: "Paris", countryCode: "  "))
            ],
            now: Self.now
        )
        XCTAssertEqual(stats.totalCups, 2)
        XCTAssertEqual(stats.uniqueCities, 1)
        XCTAssertEqual(stats.uniqueCountries, 0)
    }

    // MARK: - Favourite city

    func test_favoriteCity_picksMaxByCups() {
        let stats = GeoMapStats.compute(
            records: [
                record(place: place(cityName: "London", countryCode: "GB")),
                record(place: place(cityName: "Paris",  countryCode: "FR")),
                record(place: place(cityName: "Paris",  countryCode: "FR")),
                record(place: place(cityName: "Berlin", countryCode: "DE"))
            ],
            now: Self.now
        )
        XCTAssertEqual(stats.favoriteCity, .init(cityName: "Paris", cupsCount: 2))
    }

    func test_favoriteCity_tieBreak_alphabeticAscending() {
        // Two cities tied at 2 cups each. The sort tie-break in
        // `compute` is "ascending wins" — "Berlin" < "Paris" in
        // Unicode order, so Berlin wins. Pinning this guarantees
        // SwiftUI doesn't see flicker between equal-frequency cities
        // on every records-stream tick.
        let stats = GeoMapStats.compute(
            records: [
                record(place: place(cityName: "Paris",  countryCode: "FR")),
                record(place: place(cityName: "Paris",  countryCode: "FR")),
                record(place: place(cityName: "Berlin", countryCode: "DE")),
                record(place: place(cityName: "Berlin", countryCode: "DE"))
            ],
            now: Self.now
        )
        XCTAssertEqual(stats.favoriteCity, .init(cityName: "Berlin", cupsCount: 2))
    }

    // MARK: - Future-date defence

    func test_compute_futureRecords_areIgnored() {
        // One in the past, one one second after `now` → second one
        // must not contribute to any counter.
        let oneSecondInFuture = Self.now.addingTimeInterval(1)
        let stats = GeoMapStats.compute(
            records: [
                record(
                    place: place(cityName: "London", countryCode: "GB"),
                    date: Self.now
                ),
                record(
                    place: place(cityName: "Tokyo", countryCode: "JP"),
                    date: oneSecondInFuture
                )
            ],
            now: Self.now
        )
        XCTAssertEqual(stats.totalCups, 1)
        XCTAssertEqual(stats.uniqueCountries, 1)
        XCTAssertEqual(stats.uniqueCities, 1)
        XCTAssertEqual(stats.favoriteCity?.cityName, "London")
    }

    func test_compute_recordExactlyAtNow_isIncluded() {
        // Boundary: `record.date == now` → included (we use `<= now`).
        let stats = GeoMapStats.compute(
            records: [record(place: place(), date: Self.now)],
            now: Self.now
        )
        XCTAssertEqual(stats.totalCups, 1)
    }
}

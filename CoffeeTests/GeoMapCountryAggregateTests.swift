import XCTest
@testable import Coffee

final class GeoMapCountryAggregateTests: XCTestCase {

    // MARK: - Helpers

    /// Pinned reference instant: 2026-05-08T12:00:00Z.
    private static let now = Date(timeIntervalSince1970: 1_778_414_400)

    /// Earlier reference for first/last sip ranges. 2026-04-01T12:00:00Z.
    private static let earlier = Date(timeIntervalSince1970: 1_775_822_400)

    private func place(
        cityName: String? = "Paris",
        countryCode: String? = "FR"
    ) -> Location.Place {
        Location.Place(
            coordinates: Location.Coordinates(latitude: 48.85, longitude: 2.35),
            address: "Some address",
            cityName: cityName,
            countryCode: countryCode,
            placeTypeID: "cafe"
        )
    }

    private func record(
        place: Location.Place,
        date: Date = GeoMapCountryAggregateTests.now
    ) -> Record {
        Record.fixture(date: date, place: place)
    }

    // MARK: - Empty / boundary

    func test_compute_empty_returnsEmptyDict() {
        XCTAssertTrue(
            GeoMapCountryAggregate.compute(records: [], now: Self.now).isEmpty
        )
    }

    func test_compute_recordWithoutCountry_isExcluded() {
        let agg = GeoMapCountryAggregate.compute(
            records: [
                record(place: place(cityName: "Atlantis", countryCode: nil)),
                record(place: place(cityName: "Atlantis", countryCode: "  "))
            ],
            now: Self.now
        )
        XCTAssertTrue(agg.isEmpty, "Records with blank countryCode must not produce an aggregate.")
    }

    // MARK: - Aggregation

    func test_compute_groupsByISO_uppercasedKey() {
        // Mixed-case `"fr"` (defensive — Place.init already uppercases)
        // and `"FR"` collapse onto the canonical "FR" key.
        let result = GeoMapCountryAggregate.compute(
            records: [
                record(place: place(countryCode: "fr")),
                record(place: place(countryCode: "FR"))
            ],
            now: Self.now
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result["FR"]?.cupsCount, 2)
    }

    func test_compute_distinctCountries() {
        let result = GeoMapCountryAggregate.compute(
            records: [
                record(place: place(cityName: "Paris",  countryCode: "FR")),
                record(place: place(cityName: "London", countryCode: "GB")),
                record(place: place(cityName: "London", countryCode: "GB")),
                record(place: place(cityName: "Tokyo",  countryCode: "JP"))
            ],
            now: Self.now
        )
        XCTAssertEqual(Set(result.keys), Set(["FR", "GB", "JP"]))
        XCTAssertEqual(result["FR"]?.cupsCount, 1)
        XCTAssertEqual(result["GB"]?.cupsCount, 2)
        XCTAssertEqual(result["JP"]?.cupsCount, 1)
    }

    // MARK: - Cities breakdown

    func test_compute_citiesSortedByCountDesc_thenNameAsc() {
        let r = GeoMapCountryAggregate.compute(
            records: [
                record(place: place(cityName: "Lyon",      countryCode: "FR")),
                record(place: place(cityName: "Lyon",      countryCode: "FR")),
                record(place: place(cityName: "Marseille", countryCode: "FR")),
                record(place: place(cityName: "Bordeaux",  countryCode: "FR")),
                record(place: place(cityName: "Bordeaux",  countryCode: "FR"))
            ],
            now: Self.now
        )
        let cities = r["FR"]?.cities ?? []
        XCTAssertEqual(cities.count, 3)
        // Bordeaux 2 + Lyon 2 → tied → asc: Bordeaux first.
        XCTAssertEqual(cities.map(\.cityName), ["Bordeaux", "Lyon", "Marseille"])
        XCTAssertEqual(cities.map(\.cupsCount), [2, 2, 1])
    }

    func test_compute_blankCity_collapsesToSingleNilBucket() {
        // 1 Paris + 2 missing-city records → 2 buckets total (nil
        // collapses across `nil` and "  ").
        let r = GeoMapCountryAggregate.compute(
            records: [
                record(place: place(cityName: "Paris", countryCode: "FR")),
                record(place: place(cityName: nil,     countryCode: "FR")),
                record(place: place(cityName: "  ",    countryCode: "FR"))
            ],
            now: Self.now
        )
        let cities = r["FR"]?.cities ?? []
        XCTAssertEqual(cities.count, 2, "Blank + nil city collapse into a single nil bucket.")
        // Per-bucket counts (ordering checked separately below).
        let nilEntry = cities.first { $0.cityName == nil }
        let parisEntry = cities.first { $0.cityName == "Paris" }
        XCTAssertEqual(nilEntry?.cupsCount, 2)
        XCTAssertEqual(parisEntry?.cupsCount, 1)
    }

    func test_compute_blankCity_onTie_sortsAfterNamedCity() {
        // True tie: 1 Paris + 1 missing-city. Tie-break should put
        // the named city before the `nil`-city bucket. This pins
        // the documented "Unknown city sorts last on ties" rule
        // independent of cup-count ordering.
        let r = GeoMapCountryAggregate.compute(
            records: [
                record(place: place(cityName: "Paris", countryCode: "FR")),
                record(place: place(cityName: nil,     countryCode: "FR"))
            ],
            now: Self.now
        )
        let cities = r["FR"]?.cities ?? []
        XCTAssertEqual(cities.map(\.cupsCount), [1, 1])
        XCTAssertEqual(cities.first?.cityName, "Paris")
        XCTAssertNil(cities.last?.cityName)
    }

    // MARK: - First / last sip

    func test_compute_firstAndLastSip_pickedAcrossRecords() {
        let middle = Self.earlier.addingTimeInterval(86_400 * 5)
        let r = GeoMapCountryAggregate.compute(
            records: [
                record(place: place(countryCode: "FR"), date: middle),
                record(place: place(countryCode: "FR"), date: Self.earlier),
                record(place: place(countryCode: "FR"), date: Self.now)
            ],
            now: Self.now
        )
        XCTAssertEqual(r["FR"]?.firstSip, Self.earlier)
        XCTAssertEqual(r["FR"]?.lastSip, Self.now)
    }

    func test_compute_singleRecord_firstEqualsLast() {
        let r = GeoMapCountryAggregate.compute(
            records: [record(place: place(countryCode: "FR"), date: Self.now)],
            now: Self.now
        )
        XCTAssertEqual(r["FR"]?.firstSip, Self.now)
        XCTAssertEqual(r["FR"]?.lastSip, Self.now)
    }

    // MARK: - Future-date defence

    func test_compute_futureRecord_isIgnored() {
        let oneSecondInFuture = Self.now.addingTimeInterval(1)
        let r = GeoMapCountryAggregate.compute(
            records: [
                record(place: place(countryCode: "FR"), date: Self.now),
                record(place: place(countryCode: "JP"), date: oneSecondInFuture)
            ],
            now: Self.now
        )
        XCTAssertEqual(Set(r.keys), Set(["FR"]))
        XCTAssertNil(r["JP"])
    }

    // MARK: - Heatmap bucket

    func test_heatmapBucket_thresholds() {
        // Per `GeoMapCountryAggregate.HeatmapBucket` doc:
        //   1..9   → .low
        //   10..49 → .medium
        //   50+    → .high
        XCTAssertEqual(makeAggregate(cupsCount: 1).heatmapBucket, .low)
        XCTAssertEqual(makeAggregate(cupsCount: 9).heatmapBucket, .low)
        XCTAssertEqual(makeAggregate(cupsCount: 10).heatmapBucket, .medium)
        XCTAssertEqual(makeAggregate(cupsCount: 49).heatmapBucket, .medium)
        XCTAssertEqual(makeAggregate(cupsCount: 50).heatmapBucket, .high)
        XCTAssertEqual(makeAggregate(cupsCount: 999).heatmapBucket, .high)
    }

    func test_heatmapBucket_zeroOrNegative_returnsNil() {
        XCTAssertNil(makeAggregate(cupsCount: 0).heatmapBucket)
        XCTAssertNil(makeAggregate(cupsCount: -5).heatmapBucket)
    }

    // MARK: - Bucket helper

    private func makeAggregate(cupsCount: Int) -> GeoMapCountryAggregate {
        GeoMapCountryAggregate(
            countryCode: "FR",
            cupsCount: cupsCount,
            cities: [],
            firstSip: Self.now,
            lastSip: Self.now
        )
    }
}

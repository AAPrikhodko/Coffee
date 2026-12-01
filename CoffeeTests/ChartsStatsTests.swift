import XCTest
@testable import Coffee

final class ChartsStatsTests: XCTestCase {

    // MARK: - Reference dates

    /// 2026-04-30T12:00:00Z (matches `ChartsPeriodTests`).
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)
    /// Old enough to never collide with the registration floor.
    private static let registeredAt = Date(timeIntervalSince1970: 1_577_836_800) // 2020-01-01

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1 // Sunday
        return cal
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = hour
        return Self.calendar.date(from: comps)!
    }

    // MARK: - Builder helpers

    /// Cities merge by distance (C132), so each name sits at its own point.
    private static let cityPoints: [String: Location.Coordinates] = [
        "Boston": Location.Coordinates(latitude: 42.36, longitude: -71.06),
        "Seattle": Location.Coordinates(latitude: 47.61, longitude: -122.33)
    ]

    private func place(country: String? = "US", city: String? = "Boston") -> Location.Place {
        Location.Place(
            coordinates: city.flatMap { Self.cityPoints[$0] } ?? Location.Coordinates(latitude: 0, longitude: 0),
            address: "addr",
            cityName: city,
            countryCode: country,
            placeTypeID: "cafe"
        )
    }

    private func record(
        drinkTypeID: String = "americano",
        drinkSizeID: String = "ml250",
        amount: Decimal = 4,
        currency: String = "USD",
        date: Date,
        country: String? = "US",
        city: String? = "Boston"
    ) -> Record {
        Record.fixture(
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: Money(amount: amount, currencyCode: currency),
            date: date,
            place: place(country: country, city: city)
        )
    }

    private func snapshot(rates: [String: Decimal] = [
        "USD": Decimal(string: "1.10")!,
        "JPY": Decimal(string: "165.00")!,
        "RUB": Decimal(string: "100.00")!
    ]) -> FXSnapshot {
        FXSnapshot(
            date: Self.now,
            base: "EUR",
            fetchedAt: Self.now,
            source: "test",
            rates: rates
        )
    }

    private func compute(
        records: [Record],
        period: ChartsPeriod = .allTime,
        filters: [ChartsFilter] = [],
        measure: ChartsMeasure = .cups,
        groupBy: ChartsGroupBy = .drinkType,
        base: String = "USD",
        snapshot: FXSnapshot? = nil,
        resolver: ChartsResolver = .none
    ) -> ChartsStats {
        ChartsStats.compute(
            records: records,
            period: period,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar,
            activeFilters: filters,
            measure: measure,
            groupBy: groupBy,
            baseCurrencyCode: base,
            fxSnapshot: snapshot,
            resolver: resolver
        )
    }

    // MARK: - hasConvertedAmounts (C109)

    func test_hasConvertedAmounts_trueWhenSpentIncludesForeignCurrency() {
        let stats = compute(
            records: [record(currency: "EUR", date: date(2026, 4, 20))],
            measure: .spent,
            snapshot: snapshot()
        )
        XCTAssertTrue(stats.hasConvertedAmounts)
    }

    func test_hasConvertedAmounts_falseWhenEverythingIsInBase() {
        let stats = compute(
            records: [record(currency: "USD", date: date(2026, 4, 20))],
            measure: .spent,
            snapshot: snapshot()
        )
        XCTAssertFalse(stats.hasConvertedAmounts)
    }

    func test_hasConvertedAmounts_ignoresFreeCups() {
        let stats = compute(
            records: [record(amount: 0, currency: "EUR", date: date(2026, 4, 20))],
            measure: .spent,
            snapshot: snapshot()
        )
        XCTAssertFalse(stats.hasConvertedAmounts)
    }

    // MARK: - Empty / no-records

    func test_compute_emptyRecords_returnsZeros() {
        let stats = compute(records: [])
        XCTAssertEqual(stats.totalValue, 0)
        XCTAssertEqual(stats.items, [])
        XCTAssertEqual(stats.recordsInPeriod, 0)
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
    }

    func test_empty_factory_buildsZeroStats() {
        let s = ChartsStats.empty(
            baseCurrencyCode: "USD",
            measure: .spent,
            groupBy: .country
        )
        XCTAssertEqual(s.totalValue, 0)
        XCTAssertEqual(s.items, [])
        XCTAssertEqual(s.measure, .spent)
        XCTAssertEqual(s.groupBy, .country)
    }

    // MARK: - Period filtering

    func test_compute_recordsOutsidePeriod_areExcluded() {
        let inside = record(date: date(2026, 4, 1))
        let outside = record(date: date(2025, 12, 1)) // before April 2026
        let stats = compute(
            records: [inside, outside],
            period: .thisMonth,
            measure: .cups
        )
        XCTAssertEqual(stats.recordsInPeriod, 1)
        XCTAssertEqual(stats.totalValue, 1)
    }

    func test_compute_recordsAtIntervalBoundaries_areIncluded() {
        // April starts at 00:00 on day 1; period ends at `now` (Apr 30 12:00).
        let atStart = record(date: date(2026, 4, 1, hour: 0))
        let atEnd = record(date: Self.now)
        let stats = compute(
            records: [atStart, atEnd],
            period: .thisMonth,
            measure: .cups
        )
        XCTAssertEqual(stats.recordsInPeriod, 2)
    }

    // MARK: - Filter application

    func test_compute_drinkTypeFilter_keepsOnlyMatching() {
        let r1 = record(drinkTypeID: "americano", date: date(2026, 4, 1))
        let r2 = record(drinkTypeID: "latte", date: date(2026, 4, 2))
        let stats = compute(
            records: [r1, r2],
            filters: [ChartsFilter(kind: .drinkType, value: "americano")],
            measure: .cups
        )
        XCTAssertEqual(stats.recordsInPeriod, 1)
        XCTAssertEqual(stats.items.count, 1)
        XCTAssertEqual(stats.items.first?.id, "americano")
    }

    func test_compute_countryFilter_uppercasesBeforeMatch() {
        let r1 = record(date: date(2026, 4, 1), country: "US")
        let r2 = record(date: date(2026, 4, 2), country: "RU")
        let stats = compute(
            records: [r1, r2],
            filters: [ChartsFilter(kind: .country, value: "us")], // lowercase
            measure: .cups
        )
        XCTAssertEqual(stats.recordsInPeriod, 1)
    }

    func test_compute_recordsWithoutCountry_areExcluded_whenCountryFilterActive() {
        let r1 = record(date: date(2026, 4, 1), country: nil)
        let r2 = record(date: date(2026, 4, 2), country: "US")
        let stats = compute(
            records: [r1, r2],
            filters: [ChartsFilter(kind: .country, value: "US")],
            measure: .cups
        )
        XCTAssertEqual(stats.recordsInPeriod, 1)
    }

    func test_compute_multipleFilters_areANDed() {
        let r1 = record(drinkTypeID: "americano", date: date(2026, 4, 1), country: "US", city: "Boston")
        let r2 = record(drinkTypeID: "latte", date: date(2026, 4, 2), country: "US", city: "Boston")
        let r3 = record(drinkTypeID: "americano", date: date(2026, 4, 3), country: "US", city: "Seattle")
        let stats = compute(
            records: [r1, r2, r3],
            filters: [
                ChartsFilter(kind: .drinkType, value: "americano"),
                ChartsFilter(kind: .country, value: "US"),
                ChartsFilter(kind: .city, value: "Boston")
            ],
            measure: .cups
        )
        XCTAssertEqual(stats.recordsInPeriod, 1)
    }

    // MARK: - Grouping

    func test_compute_groupByDrinkType_bucketsByID() {
        let r1 = record(drinkTypeID: "americano", date: date(2026, 4, 1))
        let r2 = record(drinkTypeID: "americano", date: date(2026, 4, 2))
        let r3 = record(drinkTypeID: "latte", date: date(2026, 4, 3))
        let stats = compute(
            records: [r1, r2, r3],
            measure: .cups,
            groupBy: .drinkType
        )
        XCTAssertEqual(stats.items.count, 2)
        // Sorted by value desc → americano (2 cups) first.
        XCTAssertEqual(stats.items[0].id, "americano")
        XCTAssertEqual(stats.items[0].value, 2)
        XCTAssertEqual(stats.items[0].recordCount, 2)
        XCTAssertEqual(stats.items[1].id, "latte")
        XCTAssertEqual(stats.items[1].value, 1)
    }

    func test_compute_groupByCountry_uppercasesAndBuckets() {
        let r1 = record(date: date(2026, 4, 1), country: "us")
        let r2 = record(date: date(2026, 4, 2), country: "RU")
        let r3 = record(date: date(2026, 4, 3), country: "US")
        let stats = compute(
            records: [r1, r2, r3],
            measure: .cups,
            groupBy: .country
        )
        XCTAssertEqual(stats.items.count, 2)
        // US wins (2 records), filterValue uppercased.
        XCTAssertEqual(stats.items[0].id, "US")
        XCTAssertEqual(stats.items[0].filterValue, "US")
        XCTAssertEqual(stats.items[1].id, "RU")
    }

    func test_compute_groupByCountry_recordsWithoutCountry_landInUnknownNonTappable() {
        let r1 = record(date: date(2026, 4, 1), country: "US")
        let r2 = record(date: date(2026, 4, 2), country: nil)
        let stats = compute(
            records: [r1, r2],
            measure: .cups,
            groupBy: .country
        )
        XCTAssertEqual(stats.items.count, 2)
        let unknown = stats.items.first(where: { $0.id == ChartsGroupItem.unknownID })
        XCTAssertNotNil(unknown)
        XCTAssertNil(unknown?.filterValue, "Unknown groups must not be tappable")
        XCTAssertEqual(unknown?.recordCount, 1)
    }

    func test_compute_groupByCity_recordsWithoutCity_landInUnknownNonTappable() {
        let r1 = record(date: date(2026, 4, 1), city: "Boston")
        let r2 = record(date: date(2026, 4, 2), city: nil)
        let stats = compute(
            records: [r1, r2],
            measure: .cups,
            groupBy: .city
        )
        let unknown = stats.items.first(where: { $0.id == ChartsGroupItem.unknownID })
        XCTAssertNotNil(unknown)
        XCTAssertNil(unknown?.filterValue)
    }

    // MARK: - Measure: .cups

    func test_compute_measureCups_unconvertedIsAlwaysZero() {
        let r1 = record(date: date(2026, 4, 1))
        let r2 = record(drinkSizeID: "unknown_orphan_id", date: date(2026, 4, 2))
        let stats = compute(records: [r1, r2], measure: .cups)
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
        XCTAssertEqual(stats.totalValue, 2)
    }

    // MARK: - Measure: .spent

    func test_compute_measureSpent_sameCurrency_sumsExactly() {
        let r1 = record(amount: Decimal(string: "3.50")!, currency: "USD", date: date(2026, 4, 1))
        let r2 = record(amount: Decimal(string: "4.25")!, currency: "USD", date: date(2026, 4, 2))
        let stats = compute(records: [r1, r2], measure: .spent, base: "USD", snapshot: snapshot())
        XCTAssertEqual(stats.totalValue, Decimal(string: "7.75"))
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
    }

    func test_compute_measureSpent_convertsForeignCurrency() {
        // EUR-base snapshot: USD=1.10, RUB=100.00. Base currency USD:
        // EUR -> USD scales by USD/USD ratio... The convert(...) helper
        // is rate-based: value * targetRate / sourceRate.
        // 1000 RUB * (1.10 USD/EUR) / (100 RUB/EUR) = 11.00 USD.
        let r = record(amount: 1000, currency: "RUB", date: date(2026, 4, 1))
        let stats = compute(records: [r], measure: .spent, base: "USD", snapshot: snapshot())
        XCTAssertEqual(stats.totalValue, Decimal(string: "11.0"))
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
    }

    func test_compute_measureSpent_missingRate_bumpsUnconverted() {
        // Snapshot lacks GBP → record can't convert.
        let r1 = record(amount: 4, currency: "USD", date: date(2026, 4, 1))
        let r2 = record(amount: 3, currency: "GBP", date: date(2026, 4, 2))
        let stats = compute(records: [r1, r2], measure: .spent, base: "USD", snapshot: snapshot())
        XCTAssertEqual(stats.unconvertedRecordsCount, 1)
        XCTAssertEqual(stats.totalValue, 4)
        XCTAssertEqual(stats.recordsInPeriod, 2)
    }

    func test_compute_measureSpent_noSnapshot_onlySameCurrencyContributes() {
        let r1 = record(amount: 4, currency: "USD", date: date(2026, 4, 1))
        let r2 = record(amount: 1000, currency: "JPY", date: date(2026, 4, 2))
        let stats = compute(records: [r1, r2], measure: .spent, base: "USD", snapshot: nil)
        XCTAssertEqual(stats.totalValue, 4)
        XCTAssertEqual(stats.unconvertedRecordsCount, 1)
    }

    // MARK: - Measure: .liters

    func test_compute_measureLiters_sumsVolumes() {
        let resolver = ChartsResolver.fixed(volumesML: ["ml250": 250, "ml500": 500])
        let r1 = record(drinkSizeID: "ml250", date: date(2026, 4, 1))
        let r2 = record(drinkSizeID: "ml500", date: date(2026, 4, 2))
        let stats = compute(
            records: [r1, r2],
            measure: .liters,
            resolver: resolver
        )
        // 250 / 1000 + 500 / 1000 = 0.75
        XCTAssertEqual(stats.totalValue, Decimal(string: "0.75"))
        XCTAssertEqual(stats.unconvertedRecordsCount, 0)
    }

    func test_compute_measureLiters_unknownVolume_bumpsUnconverted() {
        let resolver = ChartsResolver.fixed(volumesML: ["ml250": 250])
        let r1 = record(drinkSizeID: "ml250", date: date(2026, 4, 1))
        let r2 = record(drinkSizeID: "orphan_uuid", date: date(2026, 4, 2))
        let stats = compute(
            records: [r1, r2],
            measure: .liters,
            resolver: resolver
        )
        XCTAssertEqual(stats.totalValue, Decimal(string: "0.25"))
        XCTAssertEqual(stats.unconvertedRecordsCount, 1)
        XCTAssertEqual(stats.recordsInPeriod, 2)
        // Unknown-volume record still belongs to its drinkType bucket.
        XCTAssertEqual(stats.items.count, 1)
        XCTAssertEqual(stats.items[0].recordCount, 2)
    }

    // MARK: - Percent shares

    func test_compute_percentSharesSumTo100_withinTolerance() {
        let r1 = record(drinkTypeID: "americano", date: date(2026, 4, 1))
        let r2 = record(drinkTypeID: "americano", date: date(2026, 4, 2))
        let r3 = record(drinkTypeID: "latte", date: date(2026, 4, 3))
        let stats = compute(records: [r1, r2, r3], measure: .cups)
        let sum = stats.items.reduce(0.0) { $0 + $1.percent }
        XCTAssertEqual(sum, 100.0, accuracy: 0.01)
    }

    func test_compute_zeroTotal_percentIsZero() {
        // .liters measure with all-orphan sizes → totalValue = 0,
        // but recordCount > 0. Percents must be 0, not NaN.
        let resolver = ChartsResolver.fixed(volumesML: [:])
        let r1 = record(drinkSizeID: "orphan", date: date(2026, 4, 1))
        let stats = compute(records: [r1], measure: .liters, resolver: resolver)
        XCTAssertEqual(stats.totalValue, 0)
        XCTAssertEqual(stats.items.count, 1)
        XCTAssertEqual(stats.items[0].percent, 0)
        XCTAssertFalse(stats.items[0].percent.isNaN)
    }

    // MARK: - Sorting determinism

    func test_compute_items_sortedByValueDesc_thenIDAsc() {
        // Two groups with identical value+count → tie-break by id asc.
        let r1 = record(drinkTypeID: "zebra", date: date(2026, 4, 1))
        let r2 = record(drinkTypeID: "alpha", date: date(2026, 4, 2))
        let stats = compute(records: [r1, r2], measure: .cups)
        XCTAssertEqual(stats.items.map(\.id), ["alpha", "zebra"])
    }

    // MARK: - Total = sum of items.value

    func test_compute_totalValue_equalsSumOfItemValues() {
        let r1 = record(drinkTypeID: "a", date: date(2026, 4, 1))
        let r2 = record(drinkTypeID: "a", date: date(2026, 4, 2))
        let r3 = record(drinkTypeID: "b", date: date(2026, 4, 3))
        let stats = compute(records: [r1, r2, r3], measure: .cups)
        let summed = stats.items.reduce(Decimal(0)) { $0 + $1.value }
        XCTAssertEqual(stats.totalValue, summed)
    }

    // MARK: - recordsInPeriod = sum of items.recordCount

    func test_compute_recordsInPeriod_equalsSumOfRecordCounts() {
        let r1 = record(drinkTypeID: "a", date: date(2026, 4, 1))
        let r2 = record(drinkTypeID: "b", date: date(2026, 4, 2))
        let r3 = record(drinkTypeID: "b", date: date(2026, 4, 3))
        let stats = compute(records: [r1, r2, r3], measure: .cups)
        let summed = stats.items.reduce(0) { $0 + $1.recordCount }
        XCTAssertEqual(stats.recordsInPeriod, summed)
    }

    // MARK: - totalAsMoney

    func test_totalAsMoney_returnsMoney_onlyForSpent() {
        let r = record(amount: 5, currency: "USD", date: date(2026, 4, 1))
        let spent = compute(records: [r], measure: .spent, base: "USD")
        XCTAssertEqual(spent.totalAsMoney, Money(amount: 5, currencyCode: "USD"))

        let cups = compute(records: [r], measure: .cups, base: "USD")
        XCTAssertNil(cups.totalAsMoney)
    }

    // MARK: - Filter + group composition

    func test_compute_filteredRecords_excludedFromGroups() {
        // Filter on .drinkType=americano while grouping by country.
        // Latte records must not appear anywhere — neither in totals
        // nor in country buckets.
        let r1 = record(drinkTypeID: "americano", date: date(2026, 4, 1), country: "US")
        let r2 = record(drinkTypeID: "latte", date: date(2026, 4, 2), country: "US")
        let r3 = record(drinkTypeID: "americano", date: date(2026, 4, 3), country: "RU")
        let stats = compute(
            records: [r1, r2, r3],
            filters: [ChartsFilter(kind: .drinkType, value: "americano")],
            measure: .cups,
            groupBy: .country
        )
        XCTAssertEqual(stats.recordsInPeriod, 2)
        XCTAssertEqual(stats.items.map(\.id).sorted(), ["RU", "US"])
    }
}

import XCTest
@testable import Coffee

/// Pure-core tests for `ChartsRecordsQuery.recordsForSheet(...)`.
///
/// The helper is the single source of truth for what the C49 records
/// sheet displays. The hero card's `topRightBadge` count and the row
/// count in the sheet are derived from the **same** filter pipeline,
/// so these tests focus on the four properties the C49 spec relies on:
///
/// 1. Period membership (records outside the interval are dropped).
/// 2. Active filters propagate (drink type / country / city, both
///    individually and in combination).
/// 3. Sector selection narrows further when set, including the
///    "Unknown" bucket for records missing the grouping field.
/// 4. Sort order is newest-first by `date`, ties broken by id for
///    determinism.
final class ChartsRecordsQueryTests: XCTestCase {

    // MARK: - Reference fixtures

    /// 2026-04-30T12:00:00Z. Aligns with `ChartsViewModelTests` so
    /// the period intervals here resolve identically to the VM
    /// tests when both sets are run in parallel.
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)
    /// 2020-01-01 — well below any test record date so the
    /// registration floor never collides with a period boundary.
    private static let registeredAt = Date(timeIntervalSince1970: 1_577_836_800)

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1
        return cal
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d; comps.hour = hour
        return Self.calendar.date(from: comps)!
    }

    /// Cities merge by distance (C132), so each name sits at its own point.
    private static let cityPoints: [String: Location.Coordinates] = [
        "Boston": Location.Coordinates(latitude: 42.36, longitude: -71.06),
        "New York": Location.Coordinates(latitude: 40.71, longitude: -74.01)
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
        id: UUID = UUID(),
        drinkTypeID: String = "americano",
        drinkSizeID: String = "ml250",
        amount: Decimal = 4,
        currency: String = "EUR",
        date: Date,
        country: String? = "US",
        city: String? = "Boston"
    ) -> Record {
        Record.fixture(
            id: id,
            userID: "u1",
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: Money(amount: amount, currencyCode: currency),
            date: date,
            place: place(country: country, city: city)
        )
    }

    private func runQuery(
        all: [Record],
        period: ChartsPeriod = .thisMonth,
        activeFilters: [ChartsFilter] = [],
        selection: ChartsRecordsQuery.Selection? = nil
    ) -> [Record] {
        ChartsRecordsQuery.recordsForSheet(
            all: all,
            period: period,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar,
            activeFilters: activeFilters,
            selection: selection
        )
    }

    // MARK: - Period membership

    func test_period_dropsRecordsOutsideInterval() {
        let inside = record(date: date(2026, 4, 5))
        let outside = record(date: date(2026, 3, 10))
        let result = runQuery(all: [inside, outside], period: .thisMonth)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.id, inside.id)
    }

    func test_period_includesEdgesInsideTheInterval() {
        // April 1st 00:00 (inclusive) and April 30th 12:00 (capped at now).
        let earliest = record(date: date(2026, 4, 1, hour: 0))
        let latest = record(date: date(2026, 4, 30, hour: 11))
        let result = runQuery(all: [earliest, latest], period: .thisMonth)
        XCTAssertEqual(result.count, 2)
    }

    // MARK: - Active filters

    func test_drinkTypeFilter_keepsOnlyMatchingRecords() {
        let espresso = record(drinkTypeID: "espresso", date: date(2026, 4, 5))
        let americano = record(drinkTypeID: "americano", date: date(2026, 4, 6))
        let result = runQuery(
            all: [espresso, americano],
            activeFilters: [ChartsFilter(kind: .drinkType, value: "espresso")]
        )
        XCTAssertEqual(result.map(\.id), [espresso.id])
    }

    func test_countryFilter_caseInsensitive_matchesUppercased() {
        let us = record(date: date(2026, 4, 5), country: "US")
        let ru = record(date: date(2026, 4, 6), country: "RU")
        // Filter value supplied lowercase — must still match.
        let result = runQuery(
            all: [us, ru],
            activeFilters: [ChartsFilter(kind: .country, value: "us")]
        )
        XCTAssertEqual(result.map(\.id), [us.id])
    }

    func test_cityFilter_dropsRecordsWithoutMatchingCity() {
        let boston = record(date: date(2026, 4, 5), city: "Boston")
        let nyc = record(date: date(2026, 4, 6), city: "New York")
        let nilCity = record(date: date(2026, 4, 7), city: nil)
        let result = runQuery(
            all: [boston, nyc, nilCity],
            activeFilters: [ChartsFilter(kind: .city, value: "Boston")]
        )
        XCTAssertEqual(result.map(\.id), [boston.id])
    }

    func test_combinedFilters_drinkTypeAndCountry_intersect() {
        let espressoUS = record(drinkTypeID: "espresso", date: date(2026, 4, 5), country: "US")
        let espressoRU = record(drinkTypeID: "espresso", date: date(2026, 4, 6), country: "RU")
        let americanoUS = record(drinkTypeID: "americano", date: date(2026, 4, 7), country: "US")
        let result = runQuery(
            all: [espressoUS, espressoRU, americanoUS],
            activeFilters: [
                ChartsFilter(kind: .drinkType, value: "espresso"),
                ChartsFilter(kind: .country, value: "US")
            ]
        )
        XCTAssertEqual(result.map(\.id), [espressoUS.id])
    }

    // MARK: - Sector selection

    func test_selection_drinkType_narrowsToThatBucket() {
        let espresso = record(drinkTypeID: "espresso", date: date(2026, 4, 5))
        let americano = record(drinkTypeID: "americano", date: date(2026, 4, 6))
        let result = runQuery(
            all: [espresso, americano],
            selection: .init(groupBy: .drinkType, filterValue: "espresso")
        )
        XCTAssertEqual(result.map(\.id), [espresso.id])
    }

    func test_selection_country_caseInsensitive() {
        let us = record(date: date(2026, 4, 5), country: "US")
        let ru = record(date: date(2026, 4, 6), country: "RU")
        // Selection value lowercase — must still match storage's
        // uppercase code.
        let result = runQuery(
            all: [us, ru],
            selection: .init(groupBy: .country, filterValue: "us")
        )
        XCTAssertEqual(result.map(\.id), [us.id])
    }

    func test_selection_unknownBucket_drinkType_matchesEmptyDrinkTypeIDs() {
        // drinkTypeID is required on Record, but defensively the
        // helper treats empty strings as "Unknown" — same as
        // ChartsStats.bucketKey. We can't construct an empty
        // drinkTypeID through the public init, so use a city-axis
        // Unknown selection instead, which is the realistic case.
        let bostonRecord = record(date: date(2026, 4, 5), city: "Boston")
        let unknownCity = record(date: date(2026, 4, 6), city: nil)
        let result = runQuery(
            all: [bostonRecord, unknownCity],
            selection: .init(groupBy: .city, filterValue: nil)
        )
        XCTAssertEqual(result.map(\.id), [unknownCity.id])
    }

    func test_selection_country_unknownBucket_matchesNilCountryCode() {
        let us = record(date: date(2026, 4, 5), country: "US")
        let nilCountry = record(date: date(2026, 4, 6), country: nil)
        let result = runQuery(
            all: [us, nilCountry],
            selection: .init(groupBy: .country, filterValue: nil)
        )
        XCTAssertEqual(result.map(\.id), [nilCountry.id])
    }

    func test_selection_combinedWithChipFilters_intersectsBoth() {
        // Chip filter: country = US.
        // Sector selection: drinkType = espresso.
        // Result: only the US-espresso row.
        let usEspresso = record(drinkTypeID: "espresso", date: date(2026, 4, 5), country: "US")
        let usAmericano = record(drinkTypeID: "americano", date: date(2026, 4, 6), country: "US")
        let ruEspresso = record(drinkTypeID: "espresso", date: date(2026, 4, 7), country: "RU")
        let result = runQuery(
            all: [usEspresso, usAmericano, ruEspresso],
            activeFilters: [ChartsFilter(kind: .country, value: "US")],
            selection: .init(groupBy: .drinkType, filterValue: "espresso")
        )
        XCTAssertEqual(result.map(\.id), [usEspresso.id])
    }

    // MARK: - Sort order

    func test_sortOrder_newestFirst() {
        let r1 = record(date: date(2026, 4, 1))
        let r2 = record(date: date(2026, 4, 15))
        let r3 = record(date: date(2026, 4, 30, hour: 11))
        let result = runQuery(all: [r1, r2, r3])
        XCTAssertEqual(result.map(\.id), [r3.id, r2.id, r1.id])
    }

    func test_sortOrder_tiesBrokenByIDForDeterminism() {
        // Same date — id-string ordering decides. Use UUIDs we
        // know the ascending order of so the test is readable.
        let earlierID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let laterID = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFE")!
        let a = record(id: earlierID, date: date(2026, 4, 5))
        let b = record(id: laterID, date: date(2026, 4, 5))
        let result = runQuery(all: [b, a])
        XCTAssertEqual(result.map(\.id), [earlierID, laterID])
    }

    // MARK: - Empty and edge cases

    func test_emptyInput_returnsEmpty() {
        XCTAssertEqual(runQuery(all: []).count, 0)
    }

    func test_noRecordsInPeriod_returnsEmpty() {
        let stale = record(date: date(2025, 4, 5)) // last year
        XCTAssertEqual(runQuery(all: [stale], period: .thisMonth), [])
    }
}

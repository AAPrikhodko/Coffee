import XCTest
@testable import Coffee

/// Unit tests for the C51b pure-core PDF report builder.
///
/// Scope: every cell the renderer (C51c) will paint is decided here.
/// We pin period title formatting, summary string assembly, breakdown
/// row content, record-row formatting, plus the resolution fallbacks
/// (custom drink types/sizes, place name → first address chunk). The
/// renderer can then change typography without these expectations
/// shifting underneath it.
final class ChartsPDFReportTests: XCTestCase {

    // MARK: - Reference fixtures

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2 // Monday — matches the in-app default
        return cal
    }()

    /// Human-readable locale (not POSIX) — POSIX-pinned formatters
    /// don't resolve `setLocalizedDateFormatFromTemplate` cleanly,
    /// and `String(localized:locale:)` falls back to keys when the
    /// catalog has no POSIX entries. `en_US` is the closest stable
    /// proxy for "what an English-speaking user would see".
    private static let locale = Locale(identifier: "en_US")

    private static let registeredAt = Date(timeIntervalSince1970: 1_704_067_200) // 2024-01-01
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)          // 2026-04-30 12:00 UTC

    private static let catalogs = AppCatalogs(
        drinkTypes: [
            CatalogDrinkType(id: "espresso", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "americano", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false)
        ],
        drinkSizes: [
            CatalogDrinkSize(id: "ml100", volumeML: 100, isPremium: false),
            CatalogDrinkSize(id: "ml250", volumeML: 250, isPremium: false)
        ],
        placeTypes: [
            CatalogPlaceType(id: "cafe", sfSymbolName: "cup.and.saucer.fill", emoji: "☕", isPremium: false)
        ]
    )

    // MARK: - Helpers

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12, minute: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d
        comps.hour = hour; comps.minute = minute
        return Self.calendar.date(from: comps)!
    }

    private func place(
        name: String? = "Pushkin Café",
        address: String = "12 Tverskaya St, Moscow, Russia",
        city: String? = "Moscow",
        country: String? = "RU"
    ) -> Location.Place {
        Location.Place(
            name: name,
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: address,
            cityName: city,
            countryCode: country,
            placeTypeID: "cafe"
        )
    }

    private func record(
        drinkTypeID: String = "espresso",
        drinkSizeID: String = "ml250",
        amount: Decimal = 350,
        currency: String = "USD",
        date: Date,
        place: Location.Place? = nil,
        rating: Int? = nil,
        notes: String? = nil
    ) -> Record {
        Record.fixture(
            userID: "u1",
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: Money(amount: amount, currencyCode: currency),
            date: date,
            place: place ?? self.place(),
            rating: rating,
            notes: notes
        )
    }

    private func makeStats(
        total: Decimal = 1_050,
        items: [ChartsGroupItem] = [
            ChartsGroupItem(id: "espresso", filterValue: "espresso", value: 700, recordCount: 2, percent: 66.66),
            ChartsGroupItem(id: "americano", filterValue: "americano", value: 350, recordCount: 1, percent: 33.34)
        ],
        recordsInPeriod: Int = 3,
        unconverted: Int = 0,
        measure: ChartsMeasure = .spent,
        groupBy: ChartsGroupBy = .drinkType,
        currencyCode: String = "USD"
    ) -> ChartsStats {
        ChartsStats(
            totalValue: total,
            baseCurrencyCode: currencyCode,
            measure: measure,
            groupBy: groupBy,
            items: items,
            recordsInPeriod: recordsInPeriod,
            unconvertedRecordsCount: unconverted
        )
    }

    private func build(
        period: ChartsPeriod = .thisMonth,
        records: [Record] = [],
        stats: ChartsStats? = nil,
        previousStats: ChartsStats? = nil,
        activeFilterTexts: [String] = [],
        customDrinkTypes: [UserDrinkType] = [],
        customDrinkSizes: [UserDrinkSize] = []
    ) -> ChartsPDFReport {
        ChartsPDFReport.build(
            records: records,
            stats: stats ?? makeStats(),
            previousStats: previousStats,
            activeFilterTexts: activeFilterTexts,
            period: period,
            registeredAt: Self.registeredAt,
            now: Self.now,
            catalogs: Self.catalogs,
            customDrinkTypes: customDrinkTypes,
            customDrinkSizes: customDrinkSizes,
            calendar: Self.calendar,
            locale: Self.locale,
            documentTitle: "Coffee Report",
            groupItemDisplayName: { item in
                // Mirrors what ChartsViewModel.filterDisplayResolver
                // produces in production for drink types — system
                // catalog displayName, custom UUIDs fall through.
                Self.catalogs.drinkType(id: item.id)?.displayName ?? item.id
            }
        )
    }

    // MARK: - Cover

    func test_documentTitle_isPassedThrough() {
        let report = build()
        XCTAssertEqual(report.documentTitle, "Coffee Report")
    }

    func test_periodTitle_thisMonth_isMonthAndYear() {
        let report = build(period: .thisMonth)
        // en_US_POSIX with template "MMMM yyyy" → "April 2026"
        XCTAssertEqual(report.periodTitle, "April 2026")
    }

    func test_periodTitle_thisYear_isYearOnly() {
        let report = build(period: .thisYear)
        XCTAssertEqual(report.periodTitle, "2026")
    }

    func test_periodTitle_allTime_isLocalisedAllTime() {
        let report = build(period: .allTime)
        XCTAssertEqual(report.periodTitle, "All time")
    }

    func test_periodTitle_custom_isStartEndRange() {
        let start = date(2026, 4, 1)
        let end = date(2026, 4, 15)
        let report = build(period: .custom(start: start, end: end))
        // Medium date style en_US_POSIX → "Apr 1, 2026 — Apr 15, 2026"
        XCTAssertTrue(report.periodTitle.contains("Apr 1, 2026"))
        XCTAssertTrue(report.periodTitle.contains("Apr 15, 2026"))
        XCTAssertTrue(report.periodTitle.contains("–"))
    }

    func test_activeFilterTexts_isPassedThroughInOrder() {
        let report = build(activeFilterTexts: ["Espresso", "🇷🇺 Russia"])
        XCTAssertEqual(report.activeFilterTexts, ["Espresso", "🇷🇺 Russia"])
    }

    func test_generatedAtText_includesLocalisedTimestamp() {
        let report = build()
        // Must include the localised "Generated" verb + a numeric
        // year — date format is locale-driven so we don't pin the
        // exact slash positions.
        XCTAssertTrue(report.generatedAtText.hasPrefix("Generated"))
        XCTAssertTrue(report.generatedAtText.contains("2026"))
    }

    // MARK: - Summary

    func test_summary_total_isCurrencyFormatted_forSpent() {
        let report = build(stats: makeStats(total: 1_050, currencyCode: "USD"))
        XCTAssertTrue(report.summary.totalValue.contains("1,050"))
        XCTAssertTrue(report.summary.totalValue.contains("$"))
        XCTAssertNil(report.summary.totalUnitSuffix) // currency carries its own symbol
    }

    func test_summary_total_isPlainCount_forCups() {
        let report = build(stats: makeStats(total: 12, measure: .cups))
        XCTAssertEqual(report.summary.totalValue, "12")
        XCTAssertNil(report.summary.totalUnitSuffix)
    }

    func test_summary_total_carriesUnit_forLiters() {
        let report = build(stats: makeStats(total: Decimal(string: "3.4")!, measure: .liters))
        // value = "3.4", suffix = "L" (or locale unit)
        XCTAssertEqual(report.summary.totalValue, "3.4")
        XCTAssertNotNil(report.summary.totalUnitSuffix)
    }

    func test_summary_measureLabel_matchesActiveMeasure() {
        XCTAssertEqual(build(stats: makeStats(measure: .spent)).summary.measureLabel, "Spent")
        XCTAssertEqual(build(stats: makeStats(measure: .cups)).summary.measureLabel, "Cups")
        XCTAssertEqual(build(stats: makeStats(measure: .liters)).summary.measureLabel, "Litres")
    }

    func test_summary_recordsCountText_isPluralised() {
        let one = build(stats: makeStats(recordsInPeriod: 1))
        let many = build(stats: makeStats(recordsInPeriod: 7))
        XCTAssertEqual(one.summary.recordsCountText, "1 record")
        XCTAssertEqual(many.summary.recordsCountText, "7 records")
    }

    func test_summary_unconvertedText_isOmittedAtZero() {
        let report = build(stats: makeStats(unconverted: 0))
        XCTAssertNil(report.summary.unconvertedText)
    }

    func test_summary_unconvertedText_isPresentWhenAny() {
        let report = build(stats: makeStats(unconverted: 2))
        XCTAssertNotNil(report.summary.unconvertedText)
        XCTAssertTrue(report.summary.unconvertedText!.contains("2"))
    }

    func test_summary_delta_isComputedFromPreviousStats() {
        // 1050 vs 1000 → +5%
        let prev = makeStats(total: 1_000)
        let report = build(
            stats: makeStats(total: 1_050),
            previousStats: prev
        )
        XCTAssertEqual(report.summary.delta?.direction, .up)
        XCTAssertEqual(report.summary.delta?.percent ?? 0, 5.0, accuracy: 0.01)
    }

    func test_summary_delta_isNilWhenNoPrevious() {
        let report = build(stats: makeStats(total: 1_050), previousStats: nil)
        XCTAssertNil(report.summary.delta)
    }

    // MARK: - Breakdown

    func test_breakdownTitle_byDrink_isLocalised() {
        let report = build(stats: makeStats(groupBy: .drinkType))
        XCTAssertEqual(report.breakdownTitle, "By Drink")
    }

    func test_breakdownTitle_byCountry_isLocalised() {
        let report = build(stats: makeStats(groupBy: .country))
        XCTAssertEqual(report.breakdownTitle, "By Country")
    }

    func test_breakdown_rowsPreserveStatsOrder() {
        let report = build()
        XCTAssertEqual(report.breakdown.map(\.id), ["espresso", "americano"])
    }

    func test_breakdown_colorIndex_isStableEnumeration() {
        let report = build()
        XCTAssertEqual(report.breakdown.map(\.colorIndex), [0, 1])
    }

    func test_breakdown_valueText_isFormatted() {
        let report = build()
        let espresso = report.breakdown[0]
        XCTAssertTrue(espresso.valueText.contains("700"))
        XCTAssertTrue(espresso.valueText.contains("$"))
    }

    func test_breakdown_percentText_isRoundedToInt() {
        let report = build()
        // 66.66 → 67%, 33.34 → 33%
        XCTAssertEqual(report.breakdown[0].percentText, "67%")
        XCTAssertEqual(report.breakdown[1].percentText, "33%")
    }

    func test_breakdown_recordsText_isPluralised() {
        let report = build()
        XCTAssertEqual(report.breakdown[0].recordsText, "2 records")
        XCTAssertEqual(report.breakdown[1].recordsText, "1 record")
    }

    func test_breakdown_emptyStats_producesEmptyRows() {
        let report = build(
            stats: makeStats(items: [], recordsInPeriod: 0)
        )
        XCTAssertTrue(report.breakdown.isEmpty)
    }

    // MARK: - Records

    func test_records_emptyInput_producesEmptyRows() {
        let report = build(records: [])
        XCTAssertTrue(report.records.isEmpty)
    }

    func test_records_dateAndTimeText_useUserCalendar() {
        let r = record(date: date(2026, 4, 28, hour: 14, minute: 32))
        let report = build(records: [r])
        let row = report.records[0]
        // Locale-driven ordering — en_US emits "Apr 28", en_GB "28 Apr".
        // We pin the constituent parts only.
        XCTAssertTrue(row.dateText.contains("28"))
        XCTAssertTrue(row.dateText.contains("Apr"))
        XCTAssertEqual(row.timeText, "14:32")
    }

    func test_records_drinkText_combinesTypeAndSize() {
        let r = record(drinkTypeID: "espresso", drinkSizeID: "ml250", date: date(2026, 4, 28))
        let report = build(records: [r])
        XCTAssertEqual(report.records[0].drinkText, "Espresso · 250 ml")
    }

    func test_records_drinkText_fallsBackToRawIDForUnknownType() {
        let r = record(drinkTypeID: "ghost-drink", date: date(2026, 4, 28))
        let report = build(records: [r])
        XCTAssertTrue(report.records[0].drinkText.hasPrefix("ghost-drink"))
    }

    func test_records_drinkText_resolvesCustomType() {
        let id = UUID()
        let custom = UserDrinkType(id: id, name: "Flat White", emoji: "🥛", createdAt: Self.now)
        let r = record(drinkTypeID: id.uuidString, date: date(2026, 4, 28))
        let report = build(records: [r], customDrinkTypes: [custom])
        XCTAssertTrue(report.records[0].drinkText.hasPrefix("Flat White"))
    }

    func test_records_drinkText_resolvesCustomSize() {
        let id = UUID()
        let custom = UserDrinkSize(id: id, volumeML: 333, createdAt: Self.now)
        let r = record(drinkSizeID: id.uuidString, date: date(2026, 4, 28))
        let report = build(records: [r], customDrinkSizes: [custom])
        XCTAssertTrue(report.records[0].drinkText.contains("333"))
    }

    func test_records_drinkText_omitsSizeWhenUnknown() {
        let r = record(drinkSizeID: "ghost-size", date: date(2026, 4, 28))
        let report = build(records: [r])
        // No size → just drink name, no trailing " · "
        XCTAssertEqual(report.records[0].drinkText, "Espresso")
    }

    func test_records_placeText_combinesPlaceAndCity() {
        let r = record(
            date: date(2026, 4, 28),
            place: place(name: "Pushkin Café", city: "Moscow")
        )
        let report = build(records: [r])
        XCTAssertEqual(report.records[0].placeText, "Pushkin Café · Moscow")
    }

    func test_records_placeText_fallsBackToFirstAddressChunk_whenNoName() {
        let r = record(
            date: date(2026, 4, 28),
            place: place(name: nil, address: "Tverskaya St, Moscow, Russia", city: "Moscow")
        )
        let report = build(records: [r])
        XCTAssertEqual(report.records[0].placeText, "Tverskaya St · Moscow")
    }

    func test_records_placeText_omitsCityWhenAbsent() {
        let r = record(
            date: date(2026, 4, 28),
            place: place(name: "Pushkin Café", city: nil)
        )
        let report = build(records: [r])
        XCTAssertEqual(report.records[0].placeText, "Pushkin Café")
    }

    func test_records_priceText_isCurrencyFormatted() {
        let r = record(amount: 350, currency: "USD", date: date(2026, 4, 28))
        let report = build(records: [r])
        let price = report.records[0].priceText
        XCTAssertTrue(price.contains("350"))
        XCTAssertTrue(price.contains("$"))
    }

    func test_records_orderIsPreserved() {
        let r1 = record(amount: 100, date: date(2026, 4, 1))
        let r2 = record(amount: 200, date: date(2026, 4, 2))
        let r3 = record(amount: 300, date: date(2026, 4, 3))
        // Caller hands records newest-first; report must preserve.
        let report = build(records: [r3, r2, r1])
        let prices = report.records.map(\.priceText)
        XCTAssertTrue(prices[0].contains("300"))
        XCTAssertTrue(prices[1].contains("200"))
        XCTAssertTrue(prices[2].contains("100"))
    }
}

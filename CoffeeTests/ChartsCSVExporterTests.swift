import XCTest
@testable import Coffee

/// Pure-core tests for `ChartsCSVExporter.format(...)`.
///
/// The exporter is the single source of truth for the CSV the user
/// shares from the records sheet. Its contract has three layers:
///
/// 1. **Schema**: 11 columns in the documented order, header row in
///    English. Downstream importers pin on this order.
/// 2. **Format invariants**: locale-independent decimal point,
///    `yyyy-MM-dd` / `HH:mm:ss` in the supplied calendar, ISO
///    currency / country codes, RFC 4180 escaping, CRLF endings,
///    UTF-8 BOM.
/// 3. **Resolution fallbacks**: custom drink type → system catalog
///    → raw id; same for sizes; place name → first address chunk.
///
/// Each test pins one of those properties so a regression in any
/// layer fails loudly without taking the others down with it.
final class ChartsCSVExporterTests: XCTestCase {

    // MARK: - Reference fixtures

    /// 2026-04-30T12:00:00Z. Same anchor as `ChartsViewModelTests` /
    /// `ChartsRecordsQueryTests` so date-formatted snapshots line
    /// up if we ever cross-reference them.
    private static let anchor = Date(timeIntervalSince1970: 1_777_550_400)

    /// Gregorian + UTC. Tests pin TZ explicitly so `Date` →
    /// `yyyy-MM-dd HH:mm:ss` is deterministic regardless of
    /// where the test machine lives.
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1
        return cal
    }()

    /// Smaller stand-in for `AppCatalogs.preview` so tests don't
    /// drift when the real catalog gains/loses entries. Three
    /// drinks, three sizes, all known to the exporter.
    private static let catalogs = AppCatalogs(
        drinkTypes: [
            CatalogDrinkType(id: "espresso", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "americano", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "latte", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false)
        ],
        drinkSizes: [
            CatalogDrinkSize(id: "ml100", volumeML: 100, isPremium: false),
            CatalogDrinkSize(id: "ml250", volumeML: 250, isPremium: false),
            CatalogDrinkSize(id: "ml400", volumeML: 400, isPremium: false)
        ],
        placeTypes: [
            CatalogPlaceType(id: "cafe", sfSymbolName: "cup.and.saucer.fill", emoji: "☕", isPremium: false)
        ]
    )

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12, minute: Int = 0, second: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d
        comps.hour = hour; comps.minute = minute; comps.second = second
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
        currency: String = "RUB",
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

    /// Tests run with `includeBOM: false` for cleaner string
    /// comparisons; the BOM is exercised in its own test.
    private func runExport(
        records: [Record],
        customDrinkTypes: [UserDrinkType] = [],
        customDrinkSizes: [UserDrinkSize] = []
    ) -> String {
        ChartsCSVExporter.format(
            records: records,
            catalogs: Self.catalogs,
            customDrinkTypes: customDrinkTypes,
            customDrinkSizes: customDrinkSizes,
            calendar: Self.calendar,
            includeBOM: false
        )
    }

    private func rows(of csv: String) -> [String] {
        // Strip the trailing CRLF before splitting so we don't get
        // an empty trailing row.
        csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
    }

    // MARK: - Schema

    func test_columns_orderIsStable() {
        XCTAssertEqual(ChartsCSVExporter.columns, [
            "Date", "Time", "DrinkType", "DrinkSizeML",
            "Price", "Currency", "Place", "City", "Country",
            "Rating", "Notes"
        ])
    }

    func test_emptyRecords_outputsHeaderOnly() {
        let csv = runExport(records: [])
        XCTAssertEqual(rows(of: csv), [
            "Date,Time,DrinkType,DrinkSizeML,Price,Currency,Place,City,Country,Rating,Notes"
        ])
    }

    func test_singleFullRecord_rendersAllColumns() {
        let r = record(
            drinkTypeID: "espresso",
            drinkSizeID: "ml250",
            amount: 350,
            currency: "RUB",
            date: date(2026, 4, 28, hour: 14, minute: 32, second: 17),
            place: place(name: "Pushkin Café", city: "Moscow", country: "RU"),
            rating: 5,
            notes: "Best of the day"
        )
        let csv = runExport(records: [r])
        let dataRow = rows(of: csv).last!
        XCTAssertEqual(
            dataRow,
            "2026-04-28,14:32:17,Espresso,250,350.00,RUB,Pushkin Café,Moscow,RU,5,Best of the day"
        )
    }

    // MARK: - Format invariants

    func test_lineEndings_areCRLF() {
        let r = record(date: date(2026, 4, 28))
        let csv = runExport(records: [r])
        // Two rows (header + data), each terminated with CRLF.
        XCTAssertTrue(csv.hasSuffix("\r\n"))
        XCTAssertEqual(csv.components(separatedBy: "\r\n").count - 1, 2)
    }

    func test_includeBOM_prependsByteOrderMark() {
        let csv = ChartsCSVExporter.format(
            records: [],
            catalogs: Self.catalogs,
            calendar: Self.calendar,
            includeBOM: true
        )
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}"))
    }

    func test_decimalSeparator_isAlwaysDot_regardlessOfRecordValue() {
        let r1 = record(amount: 1234.5, date: date(2026, 4, 28))
        let r2 = record(amount: 0.07, date: date(2026, 4, 29))
        let csv = runExport(records: [r1, r2])
        let dataRows = rows(of: csv).dropFirst()
        // Both prices are rendered with `.` separator + 2 decimals.
        XCTAssertTrue(dataRows.allSatisfy { $0.contains(",1234.50,") || $0.contains(",0.07,") })
    }

    func test_currencyCode_isUppercased() {
        let r = record(amount: 5, currency: "rub", date: date(2026, 4, 28))
        let csv = runExport(records: [r])
        XCTAssertTrue(csv.contains(",RUB,"))
    }

    func test_countryCode_isUppercased() {
        let r = record(date: date(2026, 4, 28), place: place(country: "ru"))
        let csv = runExport(records: [r])
        // Country sits between City and Rating (10th column).
        let dataRow = rows(of: csv).last!
        XCTAssertTrue(dataRow.contains(",Moscow,RU,"))
    }

    // MARK: - Escaping (RFC 4180)

    func test_notesWithComma_isQuoted() {
        let r = record(date: date(2026, 4, 28), notes: "Best, but a bit cold")
        let csv = runExport(records: [r])
        XCTAssertTrue(csv.contains("\"Best, but a bit cold\""))
    }

    func test_notesWithDoubleQuote_isQuotedAndEscaped() {
        let r = record(date: date(2026, 4, 28), notes: #"He said "great""#)
        let csv = runExport(records: [r])
        // Internal `"` doubled to `""`; whole field wrapped in quotes.
        XCTAssertTrue(csv.contains(#""He said ""great""""#))
    }

    func test_notesWithNewline_isQuotedAndPreserved() {
        let r = record(date: date(2026, 4, 28), notes: "Line one\nLine two")
        let csv = runExport(records: [r])
        XCTAssertTrue(csv.contains("\"Line one\nLine two\""))
    }

    func test_placeNameWithComma_isQuoted() {
        let r = record(
            date: date(2026, 4, 28),
            place: place(name: "Café, Pushkin")
        )
        let csv = runExport(records: [r])
        XCTAssertTrue(csv.contains("\"Café, Pushkin\""))
    }

    func test_csvEscape_unitCases() {
        XCTAssertEqual(ChartsCSVExporter.csvEscape(""), "")
        XCTAssertEqual(ChartsCSVExporter.csvEscape("simple"), "simple")
        XCTAssertEqual(ChartsCSVExporter.csvEscape("a,b"), "\"a,b\"")
        XCTAssertEqual(ChartsCSVExporter.csvEscape("a\"b"), #""a""b""#)
        XCTAssertEqual(ChartsCSVExporter.csvEscape("a\nb"), "\"a\nb\"")
    }

    // MARK: - Resolution fallbacks

    func test_customDrinkType_resolvesToCustomName() {
        let customID = UUID()
        let custom = UserDrinkType(
            id: customID,
            name: "Flat White",
            emoji: "🥛",
            createdAt: Self.anchor
        )
        let r = record(
            drinkTypeID: customID.uuidString,
            date: date(2026, 4, 28)
        )
        let csv = runExport(records: [r], customDrinkTypes: [custom])
        XCTAssertTrue(csv.contains(",Flat White,"))
    }

    func test_customDrinkSize_resolvesToCustomVolume() {
        let customID = UUID()
        let custom = UserDrinkSize(id: customID, volumeML: 333, createdAt: Self.anchor)
        let r = record(
            drinkSizeID: customID.uuidString,
            date: date(2026, 4, 28)
        )
        let csv = runExport(records: [r], customDrinkSizes: [custom])
        let dataRow = rows(of: csv).last!
        // DrinkSizeML is the 4th column; check it's the bare int.
        XCTAssertTrue(dataRow.contains(",333,"))
    }

    func test_unknownDrinkTypeID_fallsBackToRawID() {
        let r = record(drinkTypeID: "ghost-id", date: date(2026, 4, 28))
        let csv = runExport(records: [r])
        XCTAssertTrue(csv.contains(",ghost-id,"))
    }

    func test_unknownDrinkSizeID_emitsEmptyCell() {
        let r = record(drinkSizeID: "ghost-size", date: date(2026, 4, 28))
        let csv = runExport(records: [r])
        let dataRow = rows(of: csv).last!
        // Empty DrinkSizeML between DrinkType and Price → ",,".
        let parts = dataRow.components(separatedBy: ",")
        XCTAssertEqual(parts[3], "")
    }

    func test_placeWithoutName_fallsBackToFirstAddressChunk() {
        let r = record(
            date: date(2026, 4, 28),
            place: place(name: nil, address: "Tverskaya St, Moscow, Russia")
        )
        let csv = runExport(records: [r])
        XCTAssertTrue(csv.contains(",Tverskaya St,"))
    }

    func test_ratingNil_emitsEmptyCell() {
        let r = record(date: date(2026, 4, 28), rating: nil)
        let csv = runExport(records: [r])
        let dataRow = rows(of: csv).last!
        let parts = dataRow.components(separatedBy: ",")
        // Rating is the 10th column (index 9). Notes column (11)
        // exists and is empty here too.
        XCTAssertEqual(parts.count, 11)
        XCTAssertEqual(parts[9], "")
    }

    func test_cityAndCountryNil_emitEmptyCells() {
        let r = record(
            date: date(2026, 4, 28),
            place: place(city: nil, country: nil)
        )
        let csv = runExport(records: [r])
        let dataRow = rows(of: csv).last!
        let parts = dataRow.components(separatedBy: ",")
        XCTAssertEqual(parts[7], "") // City
        XCTAssertEqual(parts[8], "") // Country
    }

    // MARK: - Ordering

    func test_recordOrder_isPreserved() {
        // Exporter must NOT re-sort; the records sheet hands rows
        // already newest-first via `ChartsRecordsQuery`.
        let r1 = record(amount: 100, date: date(2026, 4, 1))
        let r2 = record(amount: 200, date: date(2026, 4, 2))
        let r3 = record(amount: 300, date: date(2026, 4, 3))
        let csv = runExport(records: [r3, r2, r1]) // newest-first input
        let amounts = rows(of: csv).dropFirst().map { row -> String in
            row.components(separatedBy: ",")[4] // Price column
        }
        XCTAssertEqual(amounts, ["300.00", "200.00", "100.00"])
    }

    // MARK: - Filename

    func test_suggestedFilename_isLocaleIndependent() {
        let filename = ChartsCSVDocument.suggestedFilename(
            now: date(2026, 4, 30),
            calendar: Self.calendar
        )
        XCTAssertEqual(filename, "coffee-records-2026-04-30.csv")
    }
}

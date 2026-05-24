import XCTest
@testable import Coffee

/// Tests for `SettingsCSVExportService` (Phase 7 / C79) — the
/// pure-async helper that powers Settings → About → Export records.
///
/// We test through the real public surface (one async call →
/// returns `URL`) and assert on the file the service writes:
///
/// - The file actually lands in `tmp/`.
/// - The content matches `ChartsCSVExporter.format(...)` byte-for-byte
///   for the same inputs (parity assertion: Settings export must
///   never diverge from Charts export silently).
/// - The newest-first sort is honored (records are sorted by
///   `date` descending in the output).
/// - Empty repository yields a CSV with header-only body (still a
///   valid file the user can share, even if there's no data).
@MainActor
final class SettingsCSVExportServiceTests: XCTestCase {

    // MARK: - Fixtures

    /// 2026-04-15 12:00 UTC — pinned now-clock for deterministic
    /// filename across the test run.
    /// `1_776_254_400` = 56 years (=20440 days + 14 leap-year
    /// corrections) + 104 days (Jan 31 + Feb 28 + Mar 31 + 14)
    /// + 12 h, all measured from 1970-01-01 00:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_776_254_400)
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let userID = "test-user"

    // MARK: - Tests

    func test_exportAllRecords_writesFileToTemp() async throws {
        let services = makeServices(records: [makeRecord(secondsAgo: 0)])

        let url = try await SettingsCSVExportService.exportAllRecords(
            userID: userID,
            recordRepository: services.records,
            drinkTypeRepository: services.drinkTypes,
            drinkSizeRepository: services.drinkSizes,
            placeTypeRepository: services.placeTypes,
            catalogs: services.catalogs,
            calendar: calendar,
            now: now
        )

        XCTAssertTrue(url.path.contains("tmp"), "expected tmp/ path, got \(url.path)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(url.lastPathComponent, "coffee-records-2026-04-15.csv")
    }

    func test_exportAllRecords_contentMatchesChartsCSVExporter() async throws {
        let records = [
            makeRecord(secondsAgo: 0),
            makeRecord(secondsAgo: 86_400)
        ]
        let services = makeServices(records: records)

        let url = try await SettingsCSVExportService.exportAllRecords(
            userID: userID,
            recordRepository: services.records,
            drinkTypeRepository: services.drinkTypes,
            drinkSizeRepository: services.drinkSizes,
            placeTypeRepository: services.placeTypes,
            catalogs: services.catalogs,
            calendar: calendar,
            now: now
        )
        // `String(contentsOf:encoding:.utf8)` strips the leading
        // BOM when present, so we compare bodies without BOM here.
        // BOM correctness (write-side) is locked in by
        // `ChartsCSVExporterTests` separately.
        let actual = try String(contentsOf: url, encoding: .utf8)
        let expected = ChartsCSVExporter.format(
            records: records.sorted { $0.date > $1.date },
            catalogs: services.catalogs,
            customDrinkTypes: [],
            customDrinkSizes: [],
            calendar: calendar,
            includeBOM: false
        )
        XCTAssertEqual(actual, expected)
    }

    func test_exportAllRecords_sortsNewestFirst() async throws {
        // Insert oldest-first; the export must reorder.
        let oldest = makeRecord(secondsAgo: 86_400 * 2, id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let middle = makeRecord(secondsAgo: 86_400, id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)
        let newest = makeRecord(secondsAgo: 0, id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!)
        let services = makeServices(records: [oldest, middle, newest])

        let url = try await SettingsCSVExportService.exportAllRecords(
            userID: userID,
            recordRepository: services.records,
            drinkTypeRepository: services.drinkTypes,
            drinkSizeRepository: services.drinkSizes,
            placeTypeRepository: services.placeTypes,
            catalogs: services.catalogs,
            calendar: calendar,
            now: now
        )
        let body = try String(contentsOf: url, encoding: .utf8)

        // Find the row indices of each record's date in the
        // CSV body. Newest must come before oldest.
        guard let newestRange = body.range(of: "2026-04-15"),
              let middleRange = body.range(of: "2026-04-14"),
              let oldestRange = body.range(of: "2026-04-13") else {
            XCTFail("expected three date strings in CSV body")
            return
        }
        XCTAssertLessThan(newestRange.lowerBound, middleRange.lowerBound)
        XCTAssertLessThan(middleRange.lowerBound, oldestRange.lowerBound)
    }

    func test_exportAllRecords_emptyRepository_returnsHeaderOnlyCSV() async throws {
        let services = makeServices(records: [])

        let url = try await SettingsCSVExportService.exportAllRecords(
            userID: userID,
            recordRepository: services.records,
            drinkTypeRepository: services.drinkTypes,
            drinkSizeRepository: services.drinkSizes,
            placeTypeRepository: services.placeTypes,
            catalogs: services.catalogs,
            calendar: calendar,
            now: now
        )
        // BOM stripped on `.utf8` read — see parity-test comment.
        let body = try String(contentsOf: url, encoding: .utf8)
        let expected = ChartsCSVExporter.columns.joined(separator: ",") + "\r\n"
        XCTAssertEqual(body, expected)
    }

    // MARK: - Helpers

    private struct Services {
        let records: any RecordRepository
        let drinkTypes: any UserDrinkTypeRepository
        let drinkSizes: any UserDrinkSizeRepository
        let placeTypes: any UserPlaceTypeRepository
        let catalogs: AppCatalogs
    }

    private func makeServices(records: [Record]) -> Services {
        Services(
            records: RecordRepositoryMock(seed: records),
            drinkTypes: InMemoryUserDrinkTypeRepository(),
            drinkSizes: InMemoryUserDrinkSizeRepository(),
            placeTypes: InMemoryUserPlaceTypeRepository(),
            catalogs: AppCatalogs.preview
        )
    }

    private func makeRecord(
        secondsAgo: TimeInterval,
        id: UUID = UUID()
    ) -> Record {
        let drink = AppCatalogs.preview.drinkTypes.first!
        let size = AppCatalogs.preview.drinkSizes.first!
        let placeType = AppCatalogs.preview.placeTypes.first!
        return Record(
            id: id,
            userID: userID,
            drinkTypeID: drink.id,
            drinkSizeID: size.id,
            price: Money(amount: Decimal(string: "3.50")!, currencyCode: "USD"),
            date: now.addingTimeInterval(-secondsAgo),
            place: Location.Place(
                name: "Test Cafe",
                coordinates: Location.Coordinates(latitude: 0, longitude: 0),
                address: "1 Test St",
                cityName: "Test City",
                countryCode: "US",
                placeTypeID: placeType.id
            ),
            rating: 4,
            notes: nil,
            createdAt: now,
            updatedAt: now
        )
    }
}

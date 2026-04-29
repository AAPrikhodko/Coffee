import XCTest
@testable import Coffee

// MARK: - Record (entity)

final class RecordEntityTests: XCTestCase {

    func test_init_normalisesOutOfRangeRatingToNil() {
        XCTAssertNil(Record.fixture(rating: 0).rating)
        XCTAssertNil(Record.fixture(rating: 6).rating)
        XCTAssertNil(Record.fixture(rating: -1).rating)
    }

    func test_init_keepsValidRating() {
        for value in 1...5 {
            XCTAssertEqual(Record.fixture(rating: value).rating, value)
        }
    }

    func test_init_trimsAndCollapsesWhitespaceNotesToNil() {
        XCTAssertNil(Record.fixture(notes: "").notes)
        XCTAssertNil(Record.fixture(notes: "   ").notes)
        XCTAssertNil(Record.fixture(notes: "\n\t  \n").notes)
        XCTAssertEqual(Record.fixture(notes: "  hello  ").notes, "hello")
    }

    func test_codable_roundTrip() throws {
        let original = Record.fixture(rating: 4, notes: "loved it")
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Record.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_codable_normalisesLegacyDataOnDecode() throws {
        // Hand-crafted JSON with an out-of-range rating and a
        // whitespace-only note. The decoder must funnel through the
        // designated initialiser so both values come out normalised.
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "userID": "u1",
          "drinkTypeID": "americano",
          "drinkSizeID": "ml250",
          "price": { "amount": 3.5, "currencyCode": "usd" },
          "date": 700000000,
          "place": {
            "id": "22222222-2222-2222-2222-222222222222",
            "coordinates": { "latitude": 0, "longitude": 0 },
            "address": "Anywhere",
            "placeTypeID": "cafe"
          },
          "rating": 99,
          "notes": "   ",
          "createdAt": 700000000,
          "updatedAt": 700000000
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        let record = try decoder.decode(Record.self, from: json)
        XCTAssertNil(record.rating, "out-of-range rating must collapse to nil on decode")
        XCTAssertNil(record.notes, "whitespace-only notes must collapse to nil on decode")
        XCTAssertEqual(record.price.currencyCode, "USD", "currency code should be uppercased via Money's decoder")
    }

    func test_drinkType_resolvesAgainstCatalog() {
        let catalogs = AppCatalogs.preview
        let record = Record.fixture(drinkTypeID: "americano")
        XCTAssertEqual(record.drinkType(in: catalogs)?.id, "americano")
    }

    func test_unknownDrinkTypeID_returnsNil() {
        let catalogs = AppCatalogs.preview
        let record = Record.fixture(drinkTypeID: "deprecatedID")
        XCTAssertNil(record.drinkType(in: catalogs))
    }

    // MARK: - Photo URLs (C36)

    func test_init_defaultsPhotoURLsToEmpty() {
        let record = Record.fixture()
        XCTAssertEqual(record.photoURLs, [])
    }

    func test_init_keepsPhotoURLsInOrder() {
        let urls = [
            "https://example.com/a.jpg",
            "https://example.com/b.jpg",
        ]
        XCTAssertEqual(Record.fixture(photoURLs: urls).photoURLs, urls)
    }

    func test_init_dropsBlankPhotoURLs() {
        let urls = ["https://example.com/a.jpg", "", "   ", "https://example.com/b.jpg"]
        XCTAssertEqual(
            Record.fixture(photoURLs: urls).photoURLs,
            ["https://example.com/a.jpg", "https://example.com/b.jpg"]
        )
    }

    func test_init_clampsAtMaxPhotoCount() {
        let many = (0..<(Record.maxPhotoCount + 5)).map { "https://example.com/\($0).jpg" }
        XCTAssertEqual(Record.fixture(photoURLs: many).photoURLs.count, Record.maxPhotoCount)
    }

    func test_codable_photoURLsRoundTrip() throws {
        let original = Record.fixture(photoURLs: [
            "https://example.com/a.jpg",
            "https://example.com/b.jpg",
        ])
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Record.self, from: data)
        XCTAssertEqual(decoded.photoURLs, original.photoURLs)
    }

    func test_codable_legacyJSONWithoutPhotoURLs_decodesAsEmpty() throws {
        // Pre-C36 records simply have no `photoURLs` key. The decoder
        // must funnel through `photoURLs ?? []` so existing data
        // round-trips with empty arrays rather than throwing.
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "userID": "u1",
          "drinkTypeID": "americano",
          "drinkSizeID": "ml250",
          "price": { "amount": 3.5, "currencyCode": "USD" },
          "date": 700000000,
          "place": {
            "id": "22222222-2222-2222-2222-222222222222",
            "coordinates": { "latitude": 0, "longitude": 0 },
            "address": "Anywhere",
            "placeTypeID": "cafe"
          },
          "createdAt": 700000000,
          "updatedAt": 700000000
        }
        """.data(using: .utf8)!

        let record = try JSONDecoder().decode(Record.self, from: json)
        XCTAssertEqual(record.photoURLs, [])
    }

    func test_replacingPhotos_keepsOtherFields() {
        let original = Record.fixture(notes: "loved it", photoURLs: [])
        let stamped = original.replacingPhotos(["https://example.com/a.jpg"])

        XCTAssertEqual(stamped.id, original.id)
        XCTAssertEqual(stamped.userID, original.userID)
        XCTAssertEqual(stamped.notes, original.notes)
        XCTAssertEqual(stamped.photoURLs, ["https://example.com/a.jpg"])
    }
}

// MARK: - RecordRepositoryMock

final class RecordRepositoryMockTests: XCTestCase {

    func test_create_assignsNowAsCreatedAndUpdated() async throws {
        let now = Date(timeIntervalSince1970: 800_000_000)
        let mock = RecordRepositoryMock(clock: { now })

        let original = Record.fixture(
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0)
        )
        let saved = try await mock.create(original)

        XCTAssertEqual(saved.createdAt, now)
        XCTAssertEqual(saved.updatedAt, now)
        XCTAssertEqual(saved.id, original.id)
    }

    func test_update_preservesCreatedAt_advancesUpdatedAt() async throws {
        var clockValue = Date(timeIntervalSince1970: 800_000_000)
        let mock = RecordRepositoryMock(clock: { clockValue })

        let id = UUID()
        let inserted = try await mock.create(Record.fixture(id: id))

        clockValue = Date(timeIntervalSince1970: 900_000_000)
        let updated = try await mock.update(
            Record.fixture(id: id, notes: "edited")
        )

        XCTAssertEqual(updated.createdAt, inserted.createdAt)
        XCTAssertEqual(updated.updatedAt, clockValue)
        XCTAssertEqual(updated.notes, "edited")
    }

    func test_update_unknownID_throwsNotFound() async {
        let mock = RecordRepositoryMock()
        do {
            _ = try await mock.update(Record.fixture(id: UUID()))
            XCTFail("Expected RecordRepositoryError.notFound")
        } catch let error as RecordRepositoryError {
            XCTAssertEqual(error, .notFound)
        } catch {
            XCTFail("Wrong error type: \(error)")
        }
    }

    func test_fetch_unknownID_throwsNotFound() async {
        let mock = RecordRepositoryMock()
        do {
            _ = try await mock.fetch(id: UUID())
            XCTFail("Expected RecordRepositoryError.notFound")
        } catch let error as RecordRepositoryError {
            XCTAssertEqual(error, .notFound)
        } catch {
            XCTFail("Wrong error type: \(error)")
        }
    }

    func test_delete_isIdempotent() async throws {
        let mock = RecordRepositoryMock()
        try await mock.delete(id: UUID())
        try await mock.delete(id: UUID())
        // No assertion needed — both calls returning normally is the contract.
    }

    func test_fetchPage_returnsRecordsNewestFirst() async throws {
        let oldDate = Date(timeIntervalSince1970: 100)
        let midDate = Date(timeIntervalSince1970: 200)
        let newDate = Date(timeIntervalSince1970: 300)

        let old = Record.fixture(date: oldDate)
        let mid = Record.fixture(date: midDate)
        let new = Record.fixture(date: newDate)

        let mock = RecordRepositoryMock(seed: [old, mid, new])
        let page = try await mock.fetchPage(limit: 10, cursor: nil)

        XCTAssertEqual(page.records.map(\.id), [new.id, mid.id, old.id])
        XCTAssertNil(page.cursor, "All records fit in one page → no continuation cursor")
    }

    func test_fetchPage_paginatesAcrossMultipleCalls() async throws {
        let records = (0..<5).map { offset in
            Record.fixture(
                id: UUID(),
                date: Date(timeIntervalSince1970: TimeInterval(100 * offset))
            )
        }
        let mock = RecordRepositoryMock(seed: records)

        let firstPage = try await mock.fetchPage(limit: 2, cursor: nil)
        XCTAssertEqual(firstPage.records.count, 2)
        XCTAssertNotNil(firstPage.cursor)

        let secondPage = try await mock.fetchPage(limit: 2, cursor: firstPage.cursor)
        XCTAssertEqual(secondPage.records.count, 2)
        XCTAssertNotNil(secondPage.cursor)

        let thirdPage = try await mock.fetchPage(limit: 2, cursor: secondPage.cursor)
        XCTAssertEqual(thirdPage.records.count, 1, "Last page contains the leftover record")
        XCTAssertNil(thirdPage.cursor, "Reaching the end clears the cursor")

        let allIDs = (firstPage.records + secondPage.records + thirdPage.records).map(\.id)
        XCTAssertEqual(Set(allIDs), Set(records.map(\.id)), "Pagination must visit every record exactly once")
    }

    func test_observeAll_emitsInitialStateThenUpdates() async throws {
        let seed = Record.fixture(id: UUID())
        let mock = RecordRepositoryMock(seed: [seed])

        var iterator = mock.observeAll().makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first?.count, 1, "Stream must replay current state on subscribe")

        _ = try await mock.create(Record.fixture(id: UUID()))
        let second = await iterator.next()
        XCTAssertEqual(second?.count, 2, "Stream must emit after create")

        _ = try await mock.delete(id: seed.id)
        let third = await iterator.next()
        XCTAssertEqual(third?.count, 1, "Stream must emit after delete")
    }
}

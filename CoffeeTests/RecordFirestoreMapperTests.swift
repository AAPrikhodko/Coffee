import XCTest
import FirebaseFirestore
@testable import Coffee

// MARK: - Encode

final class RecordFirestoreMapperEncodeTests: XCTestCase {

    private let mapper = RecordFirestoreMapper()

    func test_encode_writesAllRequiredScalarFields() {
        let record = Record.fixture(
            userID: "u1",
            drinkTypeID: "americano",
            drinkSizeID: "ml250",
            price: Money(amount: Decimal(string: "3.45")!, currencyCode: "USD"),
            date: Date(timeIntervalSince1970: 700_000_000),
            rating: 4,
            notes: "loved it",
            createdAt: Date(timeIntervalSince1970: 700_000_000),
            updatedAt: Date(timeIntervalSince1970: 700_000_001)
        )

        let dict = mapper.encode(record)

        XCTAssertEqual(dict["userID"] as? String, "u1")
        XCTAssertEqual(dict["drinkTypeID"] as? String, "americano")
        XCTAssertEqual(dict["drinkSizeID"] as? String, "ml250")
        XCTAssertEqual(dict["priceCurrency"] as? String, "USD")
        XCTAssertEqual(dict["rating"] as? Int, 4)
        XCTAssertEqual(dict["notes"] as? String, "loved it")
        XCTAssertNotNil(dict["date"] as? Timestamp)
        XCTAssertNotNil(dict["createdAt"] as? Timestamp)
        XCTAssertNotNil(dict["updatedAt"] as? Timestamp)
    }

    func test_encode_writesPriceAmountAsString_preservingPrecision() {
        let record = Record.fixture(
            price: Money(amount: Decimal(string: "0.10")!, currencyCode: "USD")
        )
        let dict = mapper.encode(record)
        XCTAssertEqual(
            dict["priceAmount"] as? String,
            "0.1",
            "Decimal must round-trip via string to avoid Double rounding"
        )
    }

    func test_encode_writesCoordinatesAsGeoPoint() throws {
        let place = Location.Place(
            coordinates: Location.Coordinates(latitude: 51.5, longitude: -0.12),
            address: "London",
            placeTypeID: "cafe"
        )
        let dict = mapper.encode(Record.fixture(place: place))
        let placeDict = dict["place"] as? [String: Any]
        let geo = try XCTUnwrap(placeDict?["coordinates"] as? GeoPoint)
        XCTAssertEqual(geo.latitude, 51.5, accuracy: 1e-9)
        XCTAssertEqual(geo.longitude, -0.12, accuracy: 1e-9)
    }

    // MARK: - Photo URLs (C36)

    // MARK: - Feed choice (2026-12-16)

    func test_encode_writesShareOnlyWhenKeptOutOfTheFeed() {
        XCTAssertNil(mapper.encode(Record.fixture())["share"])
        let kept = Record.fixture().sharingToFeed(false)
        XCTAssertEqual((mapper.encode(kept)["share"] as? [String: Any])?["enabled"] as? Bool, false)
    }

    func test_decode_readsTheFeedChoice() throws {
        let record = Record.fixture()
        var dict = mapper.encode(record)
        XCTAssertTrue(try mapper.decode(dict, id: record.id.uuidString).sharesToFeed)
        dict["share"] = ["enabled": false]
        XCTAssertFalse(try mapper.decode(dict, id: record.id.uuidString).sharesToFeed)
        dict["share"] = ["enabled": true]
        XCTAssertTrue(try mapper.decode(dict, id: record.id.uuidString).sharesToFeed)
    }

    func test_encode_omitsPhotoURLsWhenEmpty() {
        let record = Record.fixture(photoURLs: [])
        let dict = mapper.encode(record)
        XCTAssertNil(dict["photoURLs"], "Empty array stays out of the wire payload (legacy-shape parity)")
    }

    func test_encode_writesPhotoURLsWhenPresent() {
        let urls = ["https://example.com/a.jpg", "https://example.com/b.jpg"]
        let record = Record.fixture(photoURLs: urls)
        let dict = mapper.encode(record)
        XCTAssertEqual(dict["photoURLs"] as? [String], urls)
    }

    func test_decode_legacyDocumentWithoutPhotoURLs_yieldsEmpty() throws {
        let record = Record.fixture(photoURLs: [])
        var dict = mapper.encode(record)
        dict.removeValue(forKey: "photoURLs")
        let decoded = try mapper.decode(dict, id: record.id.uuidString)
        XCTAssertEqual(decoded.photoURLs, [])
    }

    func test_decode_filtersNonStringEntriesInPhotoURLs() throws {
        let record = Record.fixture()
        var dict = mapper.encode(record)
        dict["photoURLs"] = [
            "https://example.com/a.jpg",
            42,
            "https://example.com/b.jpg",
        ] as [Any]
        let decoded = try mapper.decode(dict, id: record.id.uuidString)
        XCTAssertEqual(
            decoded.photoURLs,
            ["https://example.com/a.jpg", "https://example.com/b.jpg"]
        )
    }

    func test_encode_omitsOptionalFieldsWhenNil() {
        let place = Location.Place(
            id: UUID(),
            name: nil,
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: "Anywhere",
            cityName: nil,
            countryCode: nil,
            placeTypeID: "cafe"
        )
        let record = Record.fixture(place: place, rating: nil, notes: nil)
        let dict = mapper.encode(record)

        XCTAssertNil(dict["rating"])
        XCTAssertNil(dict["notes"])
        let placeDict = dict["place"] as? [String: Any]
        XCTAssertNil(placeDict?["name"])
        XCTAssertNil(placeDict?["cityName"])
        XCTAssertNil(placeDict?["countryCode"])
    }
}

// MARK: - Decode / round-trip

final class RecordFirestoreMapperDecodeTests: XCTestCase {

    private let mapper = RecordFirestoreMapper()

    func test_roundTrip_preservesAllFields() throws {
        let original = Record.fixture(
            userID: "u42",
            drinkTypeID: "espresso",
            drinkSizeID: "ml100",
            price: Money(amount: Decimal(string: "12.345")!, currencyCode: "EUR"),
            date: Date(timeIntervalSince1970: 750_000_000),
            place: Location.Place(
                id: UUID(),
                name: "Best Cafe",
                coordinates: Location.Coordinates(latitude: 35.6, longitude: 139.7),
                address: "Tokyo, Japan",
                cityName: "Tokyo",
                countryCode: "JP",
                placeTypeID: "cafe",
                mapItemID: "I6FD7682FD36BB3BE"
            ),
            rating: 5,
            notes: "perfect",
            createdAt: Date(timeIntervalSince1970: 750_000_000),
            updatedAt: Date(timeIntervalSince1970: 750_000_001)
        )

        let encoded = mapper.encode(original)
        let decoded = try mapper.decode(encoded, id: original.id.uuidString)

        XCTAssertEqual(decoded, original)
    }

    func test_encode_writesMapItemIDOnlyWhenPresent() {
        let withID = Record.fixture(place: Location.Place(
            coordinates: Location.Coordinates(latitude: 41.7, longitude: 44.8),
            address: "Tbilisi",
            placeTypeID: "cafe",
            mapItemID: "IABC"
        ))
        let withoutID = Record.fixture(place: Location.Place(
            coordinates: Location.Coordinates(latitude: 41.7, longitude: 44.8),
            address: "Tbilisi",
            placeTypeID: "cafe"
        ))

        let placeWith = mapper.encode(withID)["place"] as? [String: Any]
        let placeWithout = mapper.encode(withoutID)["place"] as? [String: Any]

        XCTAssertEqual(placeWith?["mapItemID"] as? String, "IABC")
        XCTAssertNotNil(placeWithout)
        XCTAssertNil(placeWithout?["mapItemID"], "Pre-C134 wire shape stays unchanged without an identifier")
    }

    func test_decode_invalidDocumentID_throws() {
        let dict: [String: Any] = [:]
        XCTAssertThrowsError(try mapper.decode(dict, id: "not-a-uuid")) { error in
            guard case RecordFirestoreMapper.DecodingError.invalidDocumentID = error else {
                XCTFail("Wrong error: \(error)")
                return
            }
        }
    }

    func test_decode_missingRequiredField_reportsFieldPath() {
        let validRecord = Record.fixture()
        var dict = mapper.encode(validRecord)
        dict.removeValue(forKey: "priceAmount")

        XCTAssertThrowsError(try mapper.decode(dict, id: validRecord.id.uuidString)) { error in
            guard case let RecordFirestoreMapper.DecodingError.missingOrInvalidField(path) = error else {
                XCTFail("Wrong error: \(error)")
                return
            }
            XCTAssertEqual(path, "priceAmount")
        }
    }

    func test_decode_missingNestedField_reportsDottedPath() {
        let validRecord = Record.fixture()
        var dict = mapper.encode(validRecord)
        var place = dict["place"] as! [String: Any]
        place.removeValue(forKey: "address")
        dict["place"] = place

        XCTAssertThrowsError(try mapper.decode(dict, id: validRecord.id.uuidString)) { error in
            guard case let RecordFirestoreMapper.DecodingError.missingOrInvalidField(path) = error else {
                XCTFail("Wrong error: \(error)")
                return
            }
            XCTAssertEqual(path, "place.address")
        }
    }

    func test_decode_acceptsNumericPriceAmount_forForwardCompat() throws {
        let validRecord = Record.fixture()
        var dict = mapper.encode(validRecord)
        dict["priceAmount"] = 9.50  // simulate a future schema variant

        let decoded = try mapper.decode(dict, id: validRecord.id.uuidString)
        XCTAssertEqual(decoded.price.amount, Decimal(9.50))
    }
}

// MARK: - Pagination cursor

final class PaginationCursorTests: XCTestCase {

    func test_encode_decode_roundTrip() {
        let original = PaginationCursor(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            recordID: "11111111-1111-1111-1111-111111111111"
        )
        let encoded = original.encode()
        let decoded = PaginationCursor.decode(encoded)
        XCTAssertEqual(decoded?.recordID, original.recordID)
        XCTAssertEqual(
            decoded?.date.timeIntervalSince1970 ?? 0,
            original.date.timeIntervalSince1970,
            accuracy: 0.001
        )
    }

    func test_decode_garbageInput_returnsNil() {
        XCTAssertNil(PaginationCursor.decode("not-a-cursor"))
        XCTAssertNil(PaginationCursor.decode("123"))
        XCTAssertNil(PaginationCursor.decode("abc:def"))
        XCTAssertNil(PaginationCursor.decode("123:"))
    }

    func test_decode_acceptsRecordIDsContainingColons() {
        // Colons are URL-safe characters — record ids are UUIDs in
        // practice, but the cursor shouldn't break if a future code
        // path uses a richer id format.
        let cursor = PaginationCursor.decode("1700000000000:abc:def")
        XCTAssertEqual(cursor?.recordID, "abc:def")
    }
}

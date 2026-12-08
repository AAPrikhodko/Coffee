import XCTest
import FirebaseFirestore
@testable import Coffee

final class RecentPlaceFirestoreMapperTests: XCTestCase {

    private let mapper = RecentPlaceFirestoreMapper()

    private static func place(_ name: String? = "Cafe Test") -> Location.Place {
        Location.Place(
            id: UUID(uuidString: "00000000-0000-0000-0000-00000000A001")!,
            name: name,
            coordinates: Location.Coordinates(latitude: 12.34, longitude: 56.78),
            address: "Some street, City, Country",
            cityName: "City",
            countryCode: "ZZ",
            placeTypeID: "cafe",
            mapItemID: "I1234ABCD"
        )
    }

    // MARK: - Encode

    func test_encode_roundTrips() throws {
        let place = Self.place()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let recent = Location.RecentPlace(place: place, lastUsedAt: now)

        let dict = mapper.encode(recent)
        let decoded = try mapper.decode(dict, id: place.id.uuidString)

        XCTAssertEqual(decoded.place.id, place.id)
        XCTAssertEqual(decoded.place.name, place.name)
        XCTAssertEqual(decoded.place.address, place.address)
        XCTAssertEqual(decoded.place.cityName, place.cityName)
        XCTAssertEqual(decoded.place.countryCode, place.countryCode)
        XCTAssertEqual(decoded.place.placeTypeID, place.placeTypeID)
        XCTAssertEqual(decoded.place.mapItemID, "I1234ABCD")
        XCTAssertEqual(decoded.place.coordinates.latitude, 12.34, accuracy: 0.0001)
        XCTAssertEqual(decoded.place.coordinates.longitude, 56.78, accuracy: 0.0001)
        XCTAssertEqual(decoded.lastUsedAt.timeIntervalSince1970, now.timeIntervalSince1970, accuracy: 0.001)
    }

    func test_encode_omitsEmptyOptionals() {
        let place = Location.Place(
            id: UUID(),
            name: nil,
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: "X",
            cityName: nil,
            countryCode: nil,
            placeTypeID: "cafe"
        )
        let dict = mapper.encode(.init(place: place, lastUsedAt: Date()))
        let placeDict = dict["place"] as? [String: Any]
        XCTAssertNil(placeDict?["name"])
        XCTAssertNil(placeDict?["cityName"])
        XCTAssertNil(placeDict?["countryCode"])
    }

    // MARK: - Decode

    func test_decode_supportsLegacyMissingPlaceID() throws {
        // A document that's missing `place.id` falls back to the
        // document path id — covers data restored from older
        // exports / hand-edited entries.
        let id = UUID()
        let payload: [String: Any] = [
            "place": [
                "latitude": 1.0,
                "longitude": 2.0,
                "address": "X",
                "placeTypeID": "cafe"
            ],
            "lastUsedAt": Timestamp(date: Date())
        ]
        let decoded = try mapper.decode(payload, id: id.uuidString)
        XCTAssertEqual(decoded.place.id, id)
    }

    func test_decode_throwsOnInvalidID() {
        let payload: [String: Any] = [
            "place": [
                "id": "not-a-uuid",
                "latitude": 0.0,
                "longitude": 0.0,
                "address": "X",
                "placeTypeID": "cafe"
            ],
            "lastUsedAt": Timestamp(date: Date())
        ]
        XCTAssertThrowsError(try mapper.decode(payload, id: "not-a-uuid"))
    }

    func test_decode_throwsOnMissingAddress() {
        let payload: [String: Any] = [
            "place": [
                "id": UUID().uuidString,
                "latitude": 0.0,
                "longitude": 0.0,
                "placeTypeID": "cafe"
            ],
            "lastUsedAt": Timestamp(date: Date())
        ]
        XCTAssertThrowsError(try mapper.decode(payload, id: UUID().uuidString))
    }
}

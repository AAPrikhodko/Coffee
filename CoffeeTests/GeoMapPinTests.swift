import XCTest
@testable import Coffee

final class GeoMapPinTests: XCTestCase {

    private static let now = Date(timeIntervalSince1970: 1_778_414_400)

    private func place(
        coords: Location.Coordinates = Location.Coordinates(latitude: 48.85, longitude: 2.35),
        cityName: String? = "Paris",
        countryCode: String? = "FR"
    ) -> Location.Place {
        Location.Place(
            coordinates: coords,
            address: "Some address",
            cityName: cityName,
            countryCode: countryCode,
            placeTypeID: "cafe"
        )
    }

    // MARK: - Builder

    func test_from_record_carriesAllFields() {
        let id = UUID()
        let coords = Location.Coordinates(latitude: 51.5, longitude: -0.1)
        let r = Record.fixture(
            id: id,
            drinkTypeID: "espresso",
            date: Self.now,
            place: place(coords: coords, cityName: "London", countryCode: "GB"),
            photoURLs: ["https://example.com/p.jpg"]
        )

        let pin = GeoMapPin.from(r)
        XCTAssertNotNil(pin)
        XCTAssertEqual(pin?.id, id)
        XCTAssertEqual(pin?.drinkTypeID, "espresso")
        XCTAssertEqual(pin?.coordinates, coords)
        XCTAssertEqual(pin?.cityName, "London")
        XCTAssertEqual(pin?.countryCode, "GB")
        XCTAssertEqual(pin?.date, Self.now)
        XCTAssertTrue(pin?.hasPhoto == true)
    }

    func test_from_record_withoutPhotos_setsHasPhotoFalse() {
        let pin = GeoMapPin.from(
            Record.fixture(place: place(), photoURLs: [])
        )
        XCTAssertEqual(pin?.hasPhoto, false)
    }

    func test_from_record_withMissingCityCountry_propagatesNil() {
        let pin = GeoMapPin.from(
            Record.fixture(
                place: place(cityName: nil, countryCode: nil)
            )
        )
        XCTAssertNotNil(pin)
        XCTAssertNil(pin?.cityName)
        XCTAssertNil(pin?.countryCode)
    }

    func test_from_record_uppercasesCountryCode_viaPlaceInit() {
        // `Place.init` already uppercases countryCode; the pin
        // mirrors what Place stores (canonical uppercase). This
        // pins the contract so any future Place change that drops
        // the uppercasing will be caught here.
        let pin = GeoMapPin.from(
            Record.fixture(place: place(countryCode: "fr"))
        )
        XCTAssertEqual(pin?.countryCode, "FR")
    }
}

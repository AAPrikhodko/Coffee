import XCTest
@testable import Coffee

/// Unit tests for `AddRecordPrefill` (C65c — D-C65c.1).
///
/// The struct is a simple value-type wrapper today (single
/// optional field), so the tests mostly assert default behaviour
/// + Equatable conformance — both contracts callers (RootView's
/// factory closure, GeoMapTabView's prefill plumbing) rely on.
final class AddRecordPrefillTests: XCTestCase {

    func test_defaultInit_hasNilCoordinates() {
        let prefill = AddRecordPrefill()
        XCTAssertNil(prefill.coordinates)
    }

    func test_explicitNilInit_hasNilCoordinates() {
        let prefill = AddRecordPrefill(coordinates: nil)
        XCTAssertNil(prefill.coordinates)
    }

    func test_initWithCoordinates_storesValue() {
        let coord = Location.Coordinates(latitude: 41.9, longitude: 12.5)
        let prefill = AddRecordPrefill(coordinates: coord)
        XCTAssertEqual(prefill.coordinates, coord)
    }

    func test_equatable_sameCoordinatesAreEqual() {
        let a = AddRecordPrefill(coordinates: .init(latitude: 1, longitude: 2))
        let b = AddRecordPrefill(coordinates: .init(latitude: 1, longitude: 2))
        XCTAssertEqual(a, b)
    }

    func test_equatable_differentCoordinatesAreNotEqual() {
        let a = AddRecordPrefill(coordinates: .init(latitude: 1, longitude: 2))
        let b = AddRecordPrefill(coordinates: .init(latitude: 3, longitude: 4))
        XCTAssertNotEqual(a, b)
    }

    func test_equatable_nilEqualsNil() {
        XCTAssertEqual(AddRecordPrefill(), AddRecordPrefill(coordinates: nil))
    }

    // MARK: - C100a: country / currency fields

    func test_defaultInit_hasNilCountryAndCurrency() {
        let prefill = AddRecordPrefill()
        XCTAssertNil(prefill.countryCode)
        XCTAssertNil(prefill.currencyCode)
    }

    func test_initWithCountryAndCurrency_storesValues() {
        let prefill = AddRecordPrefill(
            coordinates: .init(latitude: 41.9, longitude: 12.5),
            countryCode: "IT",
            currencyCode: "EUR"
        )
        XCTAssertEqual(prefill.countryCode, "IT")
        XCTAssertEqual(prefill.currencyCode, "EUR")
    }

    func test_equatable_differentCountryCodesAreNotEqual() {
        let a = AddRecordPrefill(coordinates: nil, countryCode: "IT")
        let b = AddRecordPrefill(coordinates: nil, countryCode: "FR")
        XCTAssertNotEqual(a, b)
    }

    func test_equatable_differentCurrencyCodesAreNotEqual() {
        let a = AddRecordPrefill(coordinates: nil, currencyCode: "EUR")
        let b = AddRecordPrefill(coordinates: nil, currencyCode: "USD")
        XCTAssertNotEqual(a, b)
    }

    // MARK: - C100a.1: place field

    func test_defaultInit_hasNilPlace() {
        XCTAssertNil(AddRecordPrefill().place)
    }

    func test_initWithPlace_storesValue() {
        let stockholm = Location.Place(
            name: "Stockholm",
            coordinates: .init(latitude: 59.3293, longitude: 18.0686),
            address: "Stockholm, Sweden",
            cityName: "Stockholm",
            countryCode: "SE",
            placeTypeID: "other"
        )
        let prefill = AddRecordPrefill(
            coordinates: stockholm.coordinates,
            countryCode: "SE",
            currencyCode: "SEK",
            place: stockholm
        )
        XCTAssertEqual(prefill.place?.cityName, "Stockholm")
        XCTAssertEqual(prefill.place?.countryCode, "SE")
    }

    func test_equatable_differentPlacesAreNotEqual() {
        let a = AddRecordPrefill(place: Location.Place(
            name: "Stockholm",
            coordinates: .init(latitude: 59.3293, longitude: 18.0686),
            address: "Stockholm, Sweden",
            cityName: "Stockholm",
            countryCode: "SE",
            placeTypeID: "other"
        ))
        let b = AddRecordPrefill(place: Location.Place(
            name: "Oslo",
            coordinates: .init(latitude: 59.9139, longitude: 10.7522),
            address: "Oslo, Norway",
            cityName: "Oslo",
            countryCode: "NO",
            placeTypeID: "other"
        ))
        XCTAssertNotEqual(a, b)
    }
}

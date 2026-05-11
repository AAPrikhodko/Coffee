import XCTest
@testable import Coffee

/// Smoke tests for the C60 callout-display projection. Resolution
/// precedence (custom > system > "Coffee" fallback) is the same
/// `ChartsRecordRow` uses, so these tests pin the contract for both
/// surfaces in one place.
final class GeoMapPinDisplayTests: XCTestCase {

    private static let now = Date(timeIntervalSince1970: 1_778_414_400)

    private static let catalogs = AppCatalogs(
        drinkTypes: [
            CatalogDrinkType(id: "espresso", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false),
            CatalogDrinkType(id: "cappuccino", iconAssetName: nil, sfSymbolName: "cup.and.saucer.fill", isPremium: false)
        ],
        drinkSizes: [
            CatalogDrinkSize(id: "ml100", volumeML: 100, isPremium: false)
        ],
        placeTypes: [
            CatalogPlaceType(id: "cafe", sfSymbolName: "cup.and.saucer.fill", emoji: "☕", isPremium: false)
        ]
    )

    private func place(
        name: String? = "Pushkin Café",
        address: String = "Tverskaya 7, Moscow",
        city: String? = "Moscow",
        country: String? = "RU"
    ) -> Location.Place {
        Location.Place(
            name: name,
            coordinates: Location.Coordinates(latitude: 55.75, longitude: 37.61),
            address: address,
            cityName: city,
            countryCode: country,
            placeTypeID: "cafe"
        )
    }

    private func record(
        drink: String = "espresso",
        place p: Location.Place? = nil,
        photoURLs: [String] = []
    ) -> Record {
        Record.fixture(
            drinkTypeID: drink,
            date: Self.now,
            place: p ?? place(),
            photoURLs: photoURLs
        )
    }

    private func customDrink(name: String) -> UserDrinkType {
        UserDrinkType(
            id: UUID(),
            name: name,
            emoji: "☕️",
            createdAt: Self.now
        )
    }

    // MARK: - Title resolution

    func test_title_systemDrink_resolvesViaCatalog() {
        let r = record(drink: "espresso")
        let pin = GeoMapPin.from(r)!

        let display = GeoMapPinDisplay.build(
            pin: pin,
            record: r,
            catalogs: Self.catalogs,
            customDrinkTypes: []
        )

        // displayName comes from the catalog's localised string;
        // we only assert it's non-empty + not the fallback.
        XCTAssertFalse(display.title.isEmpty)
        XCTAssertNotEqual(display.title, String(localized: "geoMap.callout.unknownDrink"))
    }

    func test_title_customDrink_resolvesViaUserDrinkTypes() {
        let custom = customDrink(name: "Bulletproof Latte")
        let r = record(drink: custom.id.uuidString)
        let pin = GeoMapPin.from(r)!

        let display = GeoMapPinDisplay.build(
            pin: pin,
            record: r,
            catalogs: Self.catalogs,
            customDrinkTypes: [custom]
        )

        XCTAssertEqual(display.title, "Bulletproof Latte")
    }

    func test_title_unknownDrink_fallsBackToLocalisedCoffee() {
        let r = record(drink: "deprecated_xyz")
        let pin = GeoMapPin.from(r)!

        let display = GeoMapPinDisplay.build(
            pin: pin,
            record: r,
            catalogs: Self.catalogs,
            customDrinkTypes: []
        )

        XCTAssertEqual(display.title, String(localized: "geoMap.callout.unknownDrink"))
    }

    // MARK: - Subtitle resolution

    func test_subtitle_combinesPlaceAndCity() {
        let r = record(place: place(name: "Pushkin Café", city: "Moscow"))
        let pin = GeoMapPin.from(r)!

        let display = GeoMapPinDisplay.build(
            pin: pin,
            record: r,
            catalogs: Self.catalogs,
            customDrinkTypes: []
        )

        XCTAssertEqual(display.subtitle, "Pushkin Café · Moscow")
    }

    func test_subtitle_dropsCityWhenItEqualsPlace() {
        let r = record(place: place(name: "Moscow", city: "Moscow"))
        let pin = GeoMapPin.from(r)!

        let display = GeoMapPinDisplay.build(
            pin: pin,
            record: r,
            catalogs: Self.catalogs,
            customDrinkTypes: []
        )

        XCTAssertEqual(display.subtitle, "Moscow")
    }

    func test_subtitle_fallsBackToCountryCode_whenPlaceAndCityMissing() {
        // No record provided → can't surface place name; pin still
        // carries country code from the source record.
        let p = place(name: nil, address: "Somewhere", city: nil, country: "RU")
        let r = record(place: p)
        let pin = GeoMapPin.from(r)!

        let display = GeoMapPinDisplay.build(
            pin: pin,
            record: nil,           // simulate stale records snapshot
            catalogs: Self.catalogs,
            customDrinkTypes: []
        )

        XCTAssertEqual(display.subtitle, "RU")
    }

    func test_subtitle_isNil_whenAllSourcesMissing() {
        let p = place(name: nil, address: "Somewhere", city: nil, country: nil)
        let r = record(place: p)
        let pin = GeoMapPin.from(r)!

        let display = GeoMapPinDisplay.build(
            pin: pin,
            record: nil,
            catalogs: Self.catalogs,
            customDrinkTypes: []
        )

        XCTAssertNil(display.subtitle)
    }

    func test_subtitle_usesPlaceDisplayTitle_fromAddress_whenNameMissing() {
        // `Place.displayTitle` falls back to the first
        // comma-separated chunk of `address` when `name` is nil.
        let p = place(name: nil, address: "Tverskaya 7, Moscow", city: "Moscow", country: "RU")
        let r = record(place: p)
        let pin = GeoMapPin.from(r)!

        let display = GeoMapPinDisplay.build(
            pin: pin,
            record: r,
            catalogs: Self.catalogs,
            customDrinkTypes: []
        )

        XCTAssertEqual(display.subtitle, "Tverskaya 7 · Moscow")
    }
}

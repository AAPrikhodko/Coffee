import XCTest
@testable import Coffee

/// C153: the country comes from the shapes when Apple Maps gave none.
@MainActor
final class CountryFallbackTests: XCTestCase {

    private nonisolated static let pristina = Location.Coordinates(latitude: 42.6629, longitude: 21.1655)

    private func square(_ code: String, lat: ClosedRange<Double>, lon: ClosedRange<Double>) -> CountryGeometry {
        CountryGeometry(id: code, polygons: [[
            Location.Coordinates(latitude: lat.lowerBound, longitude: lon.lowerBound),
            Location.Coordinates(latitude: lat.lowerBound, longitude: lon.upperBound),
            Location.Coordinates(latitude: lat.upperBound, longitude: lon.upperBound),
            Location.Coordinates(latitude: lat.upperBound, longitude: lon.lowerBound),
            Location.Coordinates(latitude: lat.lowerBound, longitude: lon.lowerBound)
        ]])
    }

    private var neighbours: [CountryGeometry] {
        [square("AA", lat: 0...10, lon: 0...10), square("BB", lat: 0...10, lon: 10...20)]
    }

    private func place(_ coordinates: Location.Coordinates, country: String? = nil) -> Location.Place {
        Location.Place(
            name: "Dit' e Nat'", coordinates: coordinates, address: "Fazli Grajqevci 14",
            cityName: "Pristina", countryCode: country, placeTypeID: "cafe", mapItemID: "I1"
        )
    }

    /// The shapes that ship with the app, not a fixture.
    func test_bundledShapes_knowPristina() async throws {
        let shapes = try await NaturalEarthCountryRepository(bundle: Bundle(for: AddRecordViewModel.self)).loadAll()
        XCTAssertEqual(CountryFallback.countryCode(at: Self.pristina, in: shapes), "XK")
    }

    func test_nearBorder_staysEmpty_butCoastIsFine() {
        func code(_ lat: Double, _ lon: Double) -> String? {
            CountryFallback.countryCode(at: Location.Coordinates(latitude: lat, longitude: lon), in: neighbours)
        }
        XCTAssertEqual(code(5, 5), "AA")
        XCTAssertNil(code(5, 9.99), "a kilometre from BB")
        XCTAssertEqual(code(5, 0.01), "AA", "the sea next to it")
        XCTAssertNil(code(5, -5), "open sea")
    }

    func test_fillingCountry_keepsKnownCountryAndEverythingElse() async {
        let shapes = InMemoryCountryGeometryRepository(geometries: neighbours)
        let inside = Location.Coordinates(latitude: 5, longitude: 5)

        let known = place(inside, country: "ZZ")
        let keptKnown = await known.fillingCountry(from: shapes)
        XCTAssertEqual(keptKnown, known)

        let empty = place(inside)
        let filled = await empty.fillingCountry(from: shapes)
        XCTAssertEqual(filled.countryCode, "AA")
        XCTAssertEqual(filled.id, empty.id)
        XCTAssertEqual(filled.name, empty.name)
        XCTAssertEqual(filled.address, empty.address)
        XCTAssertEqual(filled.cityName, empty.cityName)
        XCTAssertEqual(filled.mapItemID, empty.mapItemID)

        let broken = InMemoryCountryGeometryRepository(throwsOnLoad: .bundleResourceMissing(name: "x"))
        let untouched = await empty.fillingCountry(from: broken)
        XCTAssertEqual(untouched, empty)
    }

    // MARK: - Saving

    private func makeVM(
        editing: Record? = nil,
        repository: RecordRepository = RecordRepositoryMock(),
        geocoding: Location.GeocodingService = Location.GeocodingServiceMock()
    ) -> AddRecordViewModel {
        let kosovo = InMemoryCountryGeometryRepository(
            geometries: [square("XK", lat: 41.9...43.2, lon: 20.0...21.8)]
        )
        return AddRecordViewModel(
            userID: "u1",
            recordRepository: repository,
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            geocodingService: geocoding,
            countryGeometryRepository: kosovo,
            currentLocationProvider: Location.CurrentLocationProviderMock(result: { CountryFallbackTests.pristina }),
            nearbyPOIService: Location.NearbyPOIServiceMock(lookup: { _, _ in [] }, failure: nil),
            editingRecord: editing
        )
    }

    /// Editing and saving an old record also repairs it.
    func test_submit_fillsTheCountry() async throws {
        let existing = Record.fixture(userID: "u1", place: place(Self.pristina))
        let repository = RecordRepositoryMock()
        _ = try await repository.create(existing)
        let vm = makeVM(editing: existing, repository: repository)
        await vm.submit()
        let saved = try XCTUnwrap(vm.savedRecord, "\(String(describing: vm.topLevelError))")
        XCTAssertEqual(saved.place.countryCode, "XK")
        XCTAssertEqual(saved.place.name, existing.place.name)
        XCTAssertEqual(saved.price, existing.price)
        XCTAssertEqual(saved.date, existing.date)
    }

    func test_autoDetect_fillsTheCountryAndItsCurrency() async {
        let vm = makeVM(geocoding: Location.GeocodingServiceMock(lookup: { _ in
            Location.GeocodedAddress(formattedAddress: "Pristina", cityName: "Pristina")
        }))
        await vm.autoDetectInitialPlaceIfNeeded()
        XCTAssertEqual(vm.draft.place?.countryCode, "XK")
        XCTAssertEqual(vm.draft.currencyCode, "EUR")
    }
}

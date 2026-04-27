import XCTest
@testable import Coffee

@MainActor
final class LocationDetailMapViewModelTests: XCTestCase {

    // MARK: - Helpers

    private static let london = Location.Coordinates(latitude: 51.5125, longitude: -0.1240)
    private static let paris  = Location.Coordinates(latitude: 48.8566, longitude: 2.3522)

    private func makeViewModel(
        initial: Location.Coordinates = london,
        geocoder: Location.GeocodingServiceMock = .init(),
        provider: Location.CurrentLocationProviderMock = .init()
    ) -> LocationDetailMapViewModel {
        LocationDetailMapViewModel(
            initialCoordinates: initial,
            placeTypeID: "cafe",
            geocodingService: geocoder,
            currentLocationProvider: provider,
            geocodeDebounce: .zero
        )
    }

    /// Polls a closure until it returns `true` or the budget expires.
    /// Lets us assert on `@Observable` state without flakey
    /// `Task.sleep` waits.
    private func waitUntil(
        timeout: TimeInterval = 2,
        condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - Init

    func test_init_seedsCoordinatesAndIdleAddress() {
        let vm = makeViewModel()
        XCTAssertEqual(vm.coordinates, Self.london)
        XCTAssertNil(vm.address)
        XCTAssertFalse(vm.isGeocoding)
        XCTAssertFalse(vm.canSelect)
    }

    // MARK: - start()

    func test_start_geocodesInitialCoordinates() async {
        let geocoder = Location.GeocodingServiceMock()
        let vm = makeViewModel(geocoder: geocoder)
        vm.start()

        await waitUntil { vm.address != nil }

        XCTAssertNotNil(vm.address)
        XCTAssertFalse(vm.isGeocoding)
        XCTAssertTrue(vm.canSelect)
        XCTAssertEqual(geocoder.recorder.calls.first, Self.london)
    }

    // MARK: - setCoordinates / debouncing

    func test_setCoordinates_updatesAndGeocodes() async {
        let geocoder = Location.GeocodingServiceMock(
            lookup: { coords in
                Location.GeocodedAddress(
                    formattedAddress: "Lat \(coords.latitude)",
                    cityName: nil,
                    countryCode: "FR",
                    countryName: "France",
                    pointOfInterestName: nil
                )
            }
        )
        let vm = makeViewModel(geocoder: geocoder)
        vm.start()
        await waitUntil { vm.address != nil }

        vm.setCoordinates(Self.paris)
        await waitUntil { vm.coordinates == Self.paris && vm.address?.countryCode == "FR" }

        XCTAssertEqual(vm.coordinates, Self.paris)
        XCTAssertEqual(vm.address?.countryCode, "FR")
    }

    func test_setCoordinates_skipsRedundantUpdate() async {
        let geocoder = Location.GeocodingServiceMock()
        let vm = makeViewModel(geocoder: geocoder)
        vm.start()
        await waitUntil { vm.address != nil }

        let baseline = geocoder.recorder.calls.count
        vm.setCoordinates(Self.london)
        // Give any pending work a tick to land.
        try? await Task.sleep(nanoseconds: 30_000_000)

        XCTAssertEqual(geocoder.recorder.calls.count, baseline)
    }

    // MARK: - apply(searchResult:)

    func test_applySearchResult_setsAddressWithoutGeocoding() {
        let geocoder = Location.GeocodingServiceMock()
        let vm = makeViewModel(geocoder: geocoder)

        let result = Location.PlaceSearchResult(
            title: "Blue Bottle",
            subtitle: "66 Mint St, San Francisco, CA",
            coordinates: Location.Coordinates(latitude: 37.7826, longitude: -122.4090),
            cityName: "San Francisco",
            countryCode: "US",
            countryName: "United States"
        )
        vm.apply(searchResult: result)

        XCTAssertEqual(vm.coordinates.latitude, 37.7826, accuracy: 0.0001)
        XCTAssertEqual(vm.address?.pointOfInterestName, "Blue Bottle")
        XCTAssertEqual(vm.address?.countryCode, "US")
        XCTAssertEqual(geocoder.recorder.calls.count, 0, "apply() must not hit the geocoder")
        XCTAssertTrue(vm.canSelect)
    }

    func test_applySearchResult_bumpsCameraNudge() {
        let vm = makeViewModel()
        let baseline = vm.cameraNudge

        vm.apply(searchResult: Location.PlaceSearchServiceMock.fixtures[0])

        XCTAssertEqual(vm.cameraNudge, baseline &+ 1)
    }

    // MARK: - centerOnUser()

    func test_centerOnUser_updatesCoordinatesOnSuccess() async {
        let provider = Location.CurrentLocationProviderMock(
            result: { Self.paris }
        )
        let vm = makeViewModel(provider: provider)

        vm.centerOnUser()
        await waitUntil { vm.coordinates == Self.paris }

        XCTAssertEqual(vm.coordinates, Self.paris)
        XCTAssertNil(vm.locationError)
        XCTAssertFalse(vm.isLocatingUser)
    }

    func test_centerOnUser_setsLocationErrorOnPermissionDenied() async {
        let provider = Location.CurrentLocationProviderMock(failure: .permissionDenied)
        let vm = makeViewModel(provider: provider)

        vm.centerOnUser()
        await waitUntil { vm.locationError != nil }

        XCTAssertEqual(vm.locationError, .permissionDenied)
        XCTAssertFalse(vm.isLocatingUser)
    }

    func test_centerOnUser_dismissErrorClears() async {
        let provider = Location.CurrentLocationProviderMock(failure: .timedOut)
        let vm = makeViewModel(provider: provider)
        vm.centerOnUser()
        await waitUntil { vm.locationError != nil }

        vm.dismissLocationError()

        XCTAssertNil(vm.locationError)
    }

    // MARK: - select()

    func test_select_failsBeforeAddressLoaded() {
        let vm = makeViewModel()
        XCTAssertFalse(vm.select())
        XCTAssertNil(vm.selectedPlace)
    }

    func test_select_buildsPlaceWithStampedTypeID() async {
        let geocoder = Location.GeocodingServiceMock(
            lookup: { _ in
                Location.GeocodedAddress(
                    formattedAddress: "5 Knightsbridge, London, UK",
                    cityName: "London",
                    countryCode: "GB",
                    countryName: "United Kingdom",
                    pointOfInterestName: "Hyde Park Corner"
                )
            }
        )
        let vm = LocationDetailMapViewModel(
            initialCoordinates: Self.london,
            placeTypeID: "restaurant",
            geocodingService: geocoder,
            currentLocationProvider: Location.CurrentLocationProviderMock(),
            geocodeDebounce: .zero
        )
        vm.start()
        await waitUntil { vm.canSelect }

        XCTAssertTrue(vm.select())
        let place = vm.selectedPlace
        XCTAssertEqual(place?.placeTypeID, "restaurant")
        XCTAssertEqual(place?.address, "5 Knightsbridge, London, UK")
        XCTAssertEqual(place?.countryCode, "GB")
        XCTAssertEqual(place?.name, "Hyde Park Corner")
    }
}

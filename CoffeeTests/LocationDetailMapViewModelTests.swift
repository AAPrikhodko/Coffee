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
        provider: Location.CurrentLocationProviderMock = .init(),
        poi: Location.NearbyPOIServiceMock = .init(lookup: { _, _ in [] })
    ) -> LocationDetailMapViewModel {
        LocationDetailMapViewModel(
            initialCoordinates: initial,
            placeTypeID: "cafe",
            geocodingService: geocoder,
            currentLocationProvider: provider,
            nearbyPOIService: poi,
            geocodeDebounce: .zero,
            poiDebounce: .zero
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

    // MARK: - C100a: select-without-address fallback + retry

    func test_canSelect_trueOnGeocodingError_fallbackPlaceUsesCoordsString() async {
        // Geocoder fails (offline / noResults). The user must
        // still be able to commit with a coordinates-string
        // fallback so they can save the record.
        let geocoder = Location.GeocodingServiceMock(failure: .noResults)
        let vm = makeViewModel(geocoder: geocoder)
        vm.start()
        await waitUntil { vm.geocodingError != nil }

        XCTAssertNil(vm.address)
        XCTAssertTrue(vm.canSelect)
        XCTAssertTrue(vm.select())

        let place = vm.selectedPlace
        XCTAssertNotNil(place)
        // Coordinates-fallback formatted to 5 decimals.
        XCTAssertEqual(
            place?.address,
            String(format: "%.5f, %.5f", Self.london.latitude, Self.london.longitude)
        )
        XCTAssertNil(place?.cityName)
        XCTAssertNil(place?.countryCode)
        XCTAssertNil(place?.name)
        XCTAssertEqual(place?.placeTypeID, "cafe")
    }

    func test_retryGeocode_clearsErrorAndRefiresLookup() async {
        // Failure followed by recovery: stateful mock toggles the
        // geocoder from "fails" to "succeeds" between the initial
        // start() and the retryGeocode() call. retryGeocode()
        // should clear the visible error and pull the recovered
        // address in.
        let stateful = StatefulGeocodingMock()
        stateful.failure = .noResults
        let vm = LocationDetailMapViewModel(
            initialCoordinates: Self.london,
            placeTypeID: "cafe",
            geocodingService: stateful,
            currentLocationProvider: Location.CurrentLocationProviderMock(),
            nearbyPOIService: Location.NearbyPOIServiceMock(lookup: { _, _ in [] }),
            geocodeDebounce: .zero,
            poiDebounce: .zero
        )
        vm.start()
        await waitUntil { vm.geocodingError != nil }
        XCTAssertNil(vm.address)

        // Toggle the mock so the next call succeeds.
        stateful.failure = nil
        stateful.next = Location.GeocodedAddress(
            formattedAddress: "55 Long Acre, London",
            cityName: "London",
            countryCode: "GB",
            countryName: "United Kingdom",
            pointOfInterestName: nil
        )

        vm.retryGeocode()
        await waitUntil { vm.address != nil }

        XCTAssertNil(vm.geocodingError)
        XCTAssertEqual(vm.address?.formattedAddress, "55 Long Acre, London")
        XCTAssertTrue(vm.canSelect)
    }

    // MARK: - Nearby POIs / snap

    private nonisolated static func poi(at coords: Location.Coordinates, name: String = "Cafe Test") -> Location.NearbyPOI {
        Location.NearbyPOI(
            name: name,
            category: .cafe,
            coordinates: coords,
            address: "\(name) address",
            cityName: "Testville",
            countryCode: "GB"
        )
    }

    func test_start_loadsNearbyPOIs() async {
        let poi = Self.poi(at: Self.london, name: "Around-London Cafe")
        let service = Location.NearbyPOIServiceMock(lookup: { _, _ in [poi] })
        let vm = makeViewModel(poi: service)
        vm.start()

        await waitUntil { !vm.nearbyPOIs.isEmpty }
        XCTAssertEqual(vm.nearbyPOIs.count, 1)
        XCTAssertFalse(vm.isLoadingPOIs)
    }

    func test_setCoordinates_snapsToPOIWithinThreshold() async {
        // POI 10m east of London centre — well inside the 30m
        // snap radius. The pin should adopt the POI's address
        // and skip the geocoder.
        let nearbyCoords = Location.Coordinates(
            latitude: Self.london.latitude,
            longitude: Self.london.longitude + 0.000130
        )
        let poi = Self.poi(at: nearbyCoords, name: "Snap Cafe")
        let service = Location.NearbyPOIServiceMock(lookup: { _, _ in [poi] })
        let geocoder = Location.GeocodingServiceMock()
        let vm = makeViewModel(geocoder: geocoder, poi: service)

        vm.start()
        await waitUntil { !vm.nearbyPOIs.isEmpty }
        let geocoderCallsBaseline = geocoder.recorder.calls.count

        // Pan a tiny bit (1m or so to trigger setCoordinates) — the
        // pin still lies inside the 30m snap radius of `poi`.
        vm.setCoordinates(nearbyCoords)
        await waitUntil { vm.address?.pointOfInterestName == "Snap Cafe" }

        XCTAssertEqual(vm.address?.pointOfInterestName, "Snap Cafe")
        XCTAssertEqual(vm.selectedPOIID, poi.id)
        XCTAssertEqual(
            geocoder.recorder.calls.count, geocoderCallsBaseline,
            "Snap path must skip the reverse-geocoder"
        )
    }

    func test_setCoordinates_doesNotSnapBeyondThreshold() async {
        // Same setup but POI is 100m away from the pin — outside
        // the 30m radius. Snap should NOT fire and we fall back
        // to the geocoder.
        let farCoords = Location.Coordinates(
            latitude: Self.london.latitude + 0.001,
            longitude: Self.london.longitude
        )
        let poi = Self.poi(at: farCoords, name: "Far Cafe")
        let service = Location.NearbyPOIServiceMock(lookup: { _, _ in [poi] })
        let geocoder = Location.GeocodingServiceMock()
        let vm = makeViewModel(geocoder: geocoder, poi: service)

        vm.start()
        await waitUntil { !vm.nearbyPOIs.isEmpty }

        vm.setCoordinates(Self.paris)
        await waitUntil { vm.coordinates == Self.paris && vm.address != nil }

        XCTAssertNil(vm.selectedPOIID)
        XCTAssertNotEqual(vm.address?.pointOfInterestName, "Far Cafe")
    }

    func test_selectPOI_setsAddressAndHighlights() {
        let poi = Self.poi(at: Self.paris, name: "Paris Pick")
        let vm = makeViewModel()
        let nudgeBefore = vm.cameraNudge

        vm.selectPOI(poi)

        XCTAssertEqual(vm.coordinates, Self.paris)
        XCTAssertEqual(vm.address?.pointOfInterestName, "Paris Pick")
        XCTAssertEqual(vm.selectedPOIID, poi.id)
        XCTAssertFalse(vm.isGeocoding)
        XCTAssertEqual(
            vm.cameraNudge,
            nudgeBefore &+ 1,
            "An explicit sheet pick must move the camera onto the chosen venue (C100c)"
        )
    }

    func test_setCoordinates_snapsToPOI_doesNotMoveCamera() async {
        let nearbyCoords = Location.Coordinates(
            latitude: Self.london.latitude,
            longitude: Self.london.longitude + 0.000130
        )
        let poi = Self.poi(at: nearbyCoords, name: "Snap Cafe")
        let service = Location.NearbyPOIServiceMock(lookup: { _, _ in [poi] })
        let vm = makeViewModel(poi: service)
        vm.start()
        await waitUntil { !vm.nearbyPOIs.isEmpty }
        let nudgeBefore = vm.cameraNudge

        vm.setCoordinates(nearbyCoords)
        await waitUntil { vm.selectedPOIID == poi.id }

        XCTAssertEqual(vm.cameraNudge, nudgeBefore)
    }

    func test_smallPan_doesNotRefetchPOIs() async {
        let service = Location.NearbyPOIServiceMock(lookup: { _, _ in [Self.poi(at: Self.london)] })
        let vm = makeViewModel(poi: service)
        vm.start()
        await waitUntil { service.recorder.calls.count == 1 }

        let nudged = Location.Coordinates(
            latitude: Self.london.latitude,
            longitude: Self.london.longitude + 0.0005
        )
        vm.setCoordinates(nudged)
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(service.recorder.calls.count, 1)
    }

    func test_largePan_refetchesPOIs() async {
        let service = Location.NearbyPOIServiceMock(lookup: { _, _ in [Self.poi(at: Self.london)] })
        let vm = makeViewModel(poi: service)
        vm.start()
        await waitUntil { service.recorder.calls.count == 1 }

        vm.setCoordinates(Self.paris)
        await waitUntil { service.recorder.calls.count >= 2 }

        XCTAssertGreaterThanOrEqual(service.recorder.calls.count, 2)
    }

    func test_mergePOIs_retainsPriorBatchOnRefetch() async {
        let first = Self.poi(at: Self.london, name: "First Cafe")
        let offsetCoords = Location.Coordinates(
            latitude: Self.london.latitude + 0.004,
            longitude: Self.london.longitude
        )
        let second = Self.poi(at: offsetCoords, name: "Second Cafe")
        var callIndex = 0
        let service = Location.NearbyPOIServiceMock(lookup: { _, _ in
            callIndex += 1
            return callIndex == 1 ? [first] : [second]
        })
        let vm = makeViewModel(poi: service)
        vm.start()
        await waitUntil { vm.nearbyPOIs.contains(where: { $0.name == "First Cafe" }) }

        vm.setCoordinates(offsetCoords)
        await waitUntil { vm.nearbyPOIs.contains(where: { $0.name == "Second Cafe" }) }

        XCTAssertTrue(vm.nearbyPOIs.contains(where: { $0.name == "First Cafe" }))
        XCTAssertTrue(vm.nearbyPOIs.contains(where: { $0.name == "Second Cafe" }))
    }

    // MARK: - Your places (C100c)

    private nonisolated static func knownPlace(
        _ name: String,
        at coords: Location.Coordinates
    ) -> Location.Place {
        Location.Place(
            name: name,
            coordinates: coords,
            address: "\(name) address",
            cityName: "Testville",
            countryCode: "GB",
            placeTypeID: "cafe"
        )
    }

    func test_nearbyKnownPlaces_surfacesOnlyWhatIsInView() {
        let inView = Self.knownPlace("The usual", at: Self.london)
        let elsewhere = Self.knownPlace("Paris spot", at: Self.paris)
        let vm = LocationDetailMapViewModel(
            initialCoordinates: Self.london,
            placeTypeID: "cafe",
            geocodingService: Location.GeocodingServiceMock(),
            currentLocationProvider: Location.CurrentLocationProviderMock(),
            nearbyPOIService: Location.NearbyPOIServiceMock(lookup: { _, _ in [] }),
            knownPlaces: [inView, elsewhere],
            geocodeDebounce: .zero,
            poiDebounce: .zero
        )

        XCTAssertEqual(vm.nearbyKnownPlaces.map(\.name), ["The usual"])
    }

    func test_selectKnownPlace_movesPinAddressAndCamera() {
        let known = Self.knownPlace("The usual", at: Self.paris)
        let vm = LocationDetailMapViewModel(
            initialCoordinates: Self.london,
            placeTypeID: "cafe",
            geocodingService: Location.GeocodingServiceMock(),
            currentLocationProvider: Location.CurrentLocationProviderMock(),
            nearbyPOIService: Location.NearbyPOIServiceMock(lookup: { _, _ in [] }),
            knownPlaces: [known],
            geocodeDebounce: .zero,
            poiDebounce: .zero
        )
        let nudgeBefore = vm.cameraNudge

        vm.selectKnownPlace(known)

        XCTAssertEqual(vm.coordinates, Self.paris)
        XCTAssertEqual(vm.address?.pointOfInterestName, "The usual")
        XCTAssertEqual(vm.address?.formattedAddress, "The usual address")
        XCTAssertNil(vm.selectedPOIID)
        XCTAssertFalse(vm.isGeocoding)
        XCTAssertEqual(vm.cameraNudge, nudgeBefore &+ 1)
    }

    // MARK: - mapItemID (C134)

    func test_select_afterPOIPick_carriesMapItemID() {
        let poi = Location.NearbyPOI(
            name: "Paris Pick",
            category: .cafe,
            coordinates: Self.paris,
            address: "Rue Test",
            countryCode: "FR",
            mapItemID: "IPARIS"
        )
        let vm = makeViewModel()
        vm.selectPOI(poi)

        XCTAssertTrue(vm.select())
        XCTAssertEqual(vm.selectedPlace?.mapItemID, "IPARIS")
    }

    func test_select_afterSearchResult_carriesMapItemID() {
        let vm = makeViewModel()
        vm.apply(searchResult: Location.PlaceSearchResult(
            title: "Blue Bottle",
            subtitle: "66 Mint St, San Francisco, CA",
            coordinates: Location.Coordinates(latitude: 37.7826, longitude: -122.4090),
            countryCode: "US",
            mapItemID: "IBLUE"
        ))

        XCTAssertTrue(vm.select())
        XCTAssertEqual(vm.selectedPlace?.mapItemID, "IBLUE")
    }

    func test_select_afterPanningOffPOI_dropsMapItemID() async {
        let poi = Location.NearbyPOI(
            name: "Paris Pick",
            category: .cafe,
            coordinates: Self.paris,
            address: "Rue Test",
            mapItemID: "IPARIS"
        )
        let vm = makeViewModel()
        vm.selectPOI(poi)
        vm.setCoordinates(Self.london)
        await waitUntil { vm.canSelect }

        XCTAssertTrue(vm.select())
        XCTAssertNil(vm.selectedPlace?.mapItemID, "A reverse-geocoded street must not inherit the café panned away from")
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
            nearbyPOIService: Location.NearbyPOIServiceMock(lookup: { _, _ in [] }),
            geocodeDebounce: .zero,
            poiDebounce: .zero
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

// MARK: - Stateful geocoding mock for retry tests

/// A two-state mock: returns `failure` when set, otherwise returns
/// `next`. Mutated from the test thread between `start()` and
/// `retryGeocode()` calls. Class storage so the inner async
/// closure observes the latest values without a copy.
private final class StatefulGeocodingMock: Location.GeocodingService, @unchecked Sendable {
    var failure: Location.GeocodingError?
    var next: Location.GeocodedAddress = .fixture

    func reverseGeocode(
        coordinates: Location.Coordinates,
        locale: Locale
    ) async throws -> Location.GeocodedAddress {
        if let failure { throw failure }
        return next
    }
}

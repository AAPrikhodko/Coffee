import XCTest
@testable import Coffee

/// Coverage for the C96 auto-detect pipeline on `AddRecordViewModel`:
/// happy path (coords → reverse-geocode → POI snap → place + place-
/// type filled), early-exit when the caller pre-set a place, silent
/// failure on permission denied, and idempotency on re-entry.
@MainActor
final class AddRecordViewModelAutoDetectTests: XCTestCase {

    // MARK: - Fixtures

    private static let now: Date = Date(timeIntervalSince1970: 1_777_550_400)

    private static let cafeCoords = Location.Coordinates(latitude: 51.5125, longitude: -0.1240)

    /// Reverse-geocode result used by the happy path. Includes
    /// city + country so the produced `Place` carries them through
    /// for stats aggregation.
    private static let cafeAddress = Location.GeocodedAddress(
        formattedAddress: "27 Monmouth St, London WC2H 9EU, United Kingdom",
        cityName: "London",
        countryCode: "GB",
        countryName: "United Kingdom",
        pointOfInterestName: nil
    )

    /// POI within the snap radius — auto-detect should override the
    /// reverse-geocoded title with the POI's name + category.
    private static let snappedCafe = Location.NearbyPOI(
        name: "Monmouth Coffee Company",
        category: .cafe,
        coordinates: cafeCoords,
        address: "27 Monmouth St, London WC2H 9EU, United Kingdom",
        cityName: "London",
        countryCode: "GB"
    )

    private func makeVM(
        currentLocation: Location.CurrentLocationProvider? = nil,
        geocoding: Location.GeocodingService? = nil,
        nearbyPOIs: [Location.NearbyPOI]? = nil,
        poiFailure: Location.NearbyPOIError? = nil,
        initialDraft: AddRecordDraft = .init(),
        defaultCurrencyCode: String = "USD",
        prefill: AddRecordPrefill? = nil
    ) -> AddRecordViewModel {
        // `Self.…` can't appear in default arguments (covariant
        // Self), so we resolve fixtures here in the body instead.
        let resolvedLocation: Location.CurrentLocationProvider = currentLocation
            ?? Location.CurrentLocationProviderMock(result: { AddRecordViewModelAutoDetectTests.cafeCoords })
        let resolvedGeocoding: Location.GeocodingService = geocoding
            ?? Location.GeocodingServiceMock(lookup: { _ in AddRecordViewModelAutoDetectTests.cafeAddress })
        let resolvedPOIs: [Location.NearbyPOI] = nearbyPOIs
            ?? [AddRecordViewModelAutoDetectTests.snappedCafe]
        return AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(),
            appCatalogs: .preview,
            defaultCurrencyCode: defaultCurrencyCode,
            geocodingService: resolvedGeocoding,
            currentLocationProvider: resolvedLocation,
            nearbyPOIService: Location.NearbyPOIServiceMock(
                lookup: { _, _ in resolvedPOIs },
                failure: poiFailure
            ),
            initialDraft: initialDraft,
            prefill: prefill,
            clock: { Self.now }
        )
    }

    // MARK: - Happy path

    func test_autoDetect_setsPlaceFromCoordsGeocodeAndSnappedPOI() async throws {
        let vm = makeVM()
        XCTAssertNil(vm.draft.place)

        await vm.autoDetectInitialPlaceIfNeeded()

        let place = try XCTUnwrap(vm.draft.place)
        XCTAssertEqual(place.name, Self.snappedCafe.name)
        XCTAssertEqual(place.address, Self.snappedCafe.address)
        XCTAssertEqual(place.cityName, Self.snappedCafe.cityName)
        XCTAssertEqual(place.countryCode, "GB")
        XCTAssertEqual(place.placeTypeID, "cafe")
        // Form-level placeTypeID is mirrored too — Step 3 wizard's
        // override picker reads from `draft.placeTypeID`, not from
        // the place struct.
        XCTAssertEqual(vm.draft.placeTypeID, "cafe")
        XCTAssertFalse(vm.isAutoDetectingPlace)
    }

    func test_autoDetect_fallsBackToOther_whenNoPOINearby() async {
        // POI list is empty — reverse-geocoded address remains, but
        // category falls back to "other" because nothing snapped.
        let vm = makeVM(nearbyPOIs: [])
        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertNotNil(vm.draft.place)
        XCTAssertEqual(vm.draft.place?.placeTypeID, "other")
        XCTAssertEqual(vm.draft.placeTypeID, "other")
        // No POI → no overriding name; geocoded address has no POI
        // name either, so the place's `name` is nil.
        XCTAssertNil(vm.draft.place?.name)
        XCTAssertEqual(vm.draft.place?.address, Self.cafeAddress.formattedAddress)
    }

    func test_autoDetect_swallowsPOIError_keepsGeocodedAddress() async {
        // POI service throws — auto-detect must still produce a
        // place built from the reverse-geocoded address.
        let vm = makeVM(poiFailure: .rateLimited)
        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertNotNil(vm.draft.place)
        XCTAssertEqual(vm.draft.place?.placeTypeID, "other")
        XCTAssertEqual(vm.draft.place?.address, Self.cafeAddress.formattedAddress)
    }

    // MARK: - Early-exit / idempotency

    func test_autoDetect_skipsWhenCallerProvidedPlace() async {
        // Calendar / GeoMap pre-fill paths — caller-supplied place
        // must not be overridden by auto-detect.
        let provided = Location.Place.fixture
        let vm = makeVM(initialDraft: AddRecordDraft(place: provided))
        await vm.autoDetectInitialPlaceIfNeeded()
        XCTAssertEqual(vm.draft.place?.id, provided.id)
        // Running it again is also a no-op — defensive.
        await vm.autoDetectInitialPlaceIfNeeded()
        XCTAssertEqual(vm.draft.place?.id, provided.id)
    }

    func test_autoDetect_runsOnlyOncePerVMSession() async {
        // First run picks up the place; second run must be a no-op
        // even if the user manually cleared the place between
        // invocations (would clobber a deliberate clear otherwise).
        let provider = Location.CurrentLocationProviderMock(result: { Self.cafeCoords })
        let vm = makeVM(currentLocation: provider)

        await vm.autoDetectInitialPlaceIfNeeded()
        XCTAssertEqual(provider.recorder.count, 1)

        // Simulate a manual clear — re-running auto-detect should
        // not call the provider again.
        vm.draft.place = nil
        await vm.autoDetectInitialPlaceIfNeeded()
        XCTAssertEqual(provider.recorder.count, 1)
    }

    // MARK: - Silent failure

    func test_autoDetect_silentOnPermissionDenied() async {
        let provider = Location.CurrentLocationProviderMock(
            result: { Self.cafeCoords },
            failure: .permissionDenied
        )
        let vm = makeVM(currentLocation: provider)

        await vm.autoDetectInitialPlaceIfNeeded()

        // Failure path: place stays nil, no top-level error banner,
        // isAutoDetectingPlace cleanly resets so the map preview
        // drops the spinner overlay.
        XCTAssertNil(vm.draft.place)
        XCTAssertNil(vm.topLevelError)
        XCTAssertFalse(vm.isAutoDetectingPlace)
    }

    // MARK: - C100a: prefill country / currency

    func test_autoDetect_skipsWhenPrefillCarriesCountryCode() async {
        // Country detail sheet → "Add coffee in Italy" CTA. The
        // user explicitly chose Italy; running auto-detect would
        // silently reverse-geocode their actual GPS location and
        // turn the country anchor into "a cafe in Berlin".
        let provider = Location.CurrentLocationProviderMock(result: { Self.cafeCoords })
        let vm = makeVM(
            currentLocation: provider,
            prefill: AddRecordPrefill(
                coordinates: .init(latitude: 41.9, longitude: 12.5),
                countryCode: "IT",
                currencyCode: "EUR"
            )
        )

        await vm.autoDetectInitialPlaceIfNeeded()

        // Pipeline is skipped — provider must not be hit.
        XCTAssertEqual(provider.recorder.count, 0)
        XCTAssertNil(vm.draft.place)
    }

    func test_autoDetect_runsWhenPrefillCarriesOnlyCoordinates() async {
        // Long-press flow on empty Pins map: prefill carries only
        // coordinates (no countryCode / currencyCode). Auto-detect
        // should still run — the long-press anchor is the *camera*,
        // the place itself comes from the device GPS like usual.
        let provider = Location.CurrentLocationProviderMock(result: { Self.cafeCoords })
        let vm = makeVM(
            currentLocation: provider,
            prefill: AddRecordPrefill(coordinates: Self.cafeCoords)
        )

        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertEqual(provider.recorder.count, 1)
        XCTAssertNotNil(vm.draft.place)
    }

    func test_init_seedsCurrencyFromPrefill_overProfileDefault() {
        let vm = makeVM(
            defaultCurrencyCode: "USD",
            prefill: AddRecordPrefill(
                coordinates: nil,
                countryCode: "IT",
                currencyCode: "EUR"
            )
        )
        XCTAssertEqual(vm.draft.currencyCode, "EUR")
    }

    func test_init_seedsCurrencyFromProfile_whenPrefillCurrencyIsNil() {
        let vm = makeVM(
            defaultCurrencyCode: "USD",
            prefill: AddRecordPrefill(coordinates: nil, countryCode: "IT")
        )
        XCTAssertEqual(vm.draft.currencyCode, "USD")
    }

    func test_init_keepsExplicitDraftCurrency_overPrefillCurrency() {
        // Caller-provided draft currency wins over *both* prefill
        // and profile default — covers the (rare but possible)
        // future case where a different entry point also pre-fills
        // a currency on the draft itself.
        var draft = AddRecordDraft()
        draft.currencyCode = "JPY"
        let vm = makeVM(
            initialDraft: draft,
            defaultCurrencyCode: "USD",
            prefill: AddRecordPrefill(coordinates: nil, currencyCode: "EUR")
        )
        XCTAssertEqual(vm.draft.currencyCode, "JPY")
    }

    func test_autoDetect_silentOnGeocodeFailure() async {
        let geocoder = Location.GeocodingServiceMock(
            lookup: { _ in Self.cafeAddress },
            failure: .noResults
        )
        let vm = makeVM(geocoding: geocoder)
        await vm.autoDetectInitialPlaceIfNeeded()
        XCTAssertNil(vm.draft.place)
        XCTAssertNil(vm.topLevelError)
        XCTAssertFalse(vm.isAutoDetectingPlace)
    }
}

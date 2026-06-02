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

    func test_autoDetect_keepsPrefilledCapitalPlace_whenCountryCTAFlow() async {
        // C100a.1 end-to-end: GeoMap → "Add coffee in Sweden" CTA
        // hands the form an `initialDraft.place` (Stockholm, from
        // the capital table) AND a prefill carrying countryCode +
        // currencyCode. Auto-detect must skip (countryCode set),
        // leaving the prefilled Stockholm place untouched.
        let stockholm = Location.Place(
            name: "Stockholm",
            coordinates: .init(latitude: 59.3293, longitude: 18.0686),
            address: "Stockholm, Sweden",
            cityName: "Stockholm",
            countryCode: "SE",
            placeTypeID: "other"
        )
        let provider = Location.CurrentLocationProviderMock(result: { Self.cafeCoords })
        let vm = makeVM(
            currentLocation: provider,
            initialDraft: AddRecordDraft(place: stockholm),
            prefill: AddRecordPrefill(
                coordinates: stockholm.coordinates,
                countryCode: "SE",
                currencyCode: "SEK",
                place: stockholm
            )
        )

        XCTAssertEqual(vm.draft.place?.id, stockholm.id)

        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertEqual(vm.draft.place?.id, stockholm.id)
        XCTAssertEqual(vm.draft.place?.cityName, "Stockholm")
        XCTAssertEqual(provider.recorder.count, 0, "Country-CTA flow must not poll GPS")
    }

    func test_autoDetect_usesPrefillCoordinatesInsteadOfGPS_whenLongPressFlow() async {
        // C100a.2: long-press flow on empty Pins map. Prefill
        // carries the long-pressed coordinates (no countryCode).
        // Auto-detect must reverse-geocode the **prefill** point,
        // not poll GPS — the user's physical location is in a
        // different country (the simulator's "Paris" default in
        // this scenario), and using GPS would produce a Paris
        // place even though the user explicitly tapped Tokyo.
        let tokyoCoords = Location.Coordinates(latitude: 35.6762, longitude: 139.6503)
        let tokyoAddress = Location.GeocodedAddress(
            formattedAddress: "Shibuya, Tokyo, Japan",
            cityName: "Tokyo",
            countryCode: "JP",
            countryName: "Japan",
            pointOfInterestName: nil
        )
        let geocoder = Location.GeocodingServiceMock(lookup: { coords in
            // Mock: reverse-geocode any coords to "Tokyo, JP" so
            // we can assert the input was the prefill, not the
            // simulator default.
            XCTAssertEqual(coords, tokyoCoords)
            return tokyoAddress
        })
        let parisProvider = Location.CurrentLocationProviderMock(
            result: { Self.cafeCoords } // London/cafeCoords stand-in for "device GPS"
        )
        let vm = makeVM(
            currentLocation: parisProvider,
            geocoding: geocoder,
            nearbyPOIs: [],
            defaultCurrencyCode: "RUB",
            prefill: AddRecordPrefill(coordinates: tokyoCoords)
        )

        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertEqual(parisProvider.recorder.count, 0, "Long-press flow must not poll GPS")
        XCTAssertEqual(vm.draft.place?.countryCode, "JP")
        XCTAssertEqual(vm.draft.place?.cityName, "Tokyo")
        XCTAssertEqual(vm.draft.place?.coordinates, tokyoCoords)
        // C100a.1 currency-swap should still kick in for the
        // prefill-coords path: detected JP → JPY (assuming JP is
        // in CurrencyCatalog).
        XCTAssertEqual(vm.draft.currencyCode, "JPY")
    }

    func test_autoDetect_pollsGPS_whenNoPrefillCoordinates() async {
        // Home / Calendar flow: no prefill at all. Auto-detect
        // falls back to the device GPS provider as before.
        let provider = Location.CurrentLocationProviderMock(result: { Self.cafeCoords })
        let vm = makeVM(currentLocation: provider, prefill: nil)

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

    // MARK: - C100a.1: currency follows detected country

    /// French address (`countryCode = "FR"`) returned from the
    /// reverse-geocoder. Exercises the "user is in Paris" pattern.
    private static let parisAddress = Location.GeocodedAddress(
        formattedAddress: "1 Place Vendôme, 75001 Paris, France",
        cityName: "Paris",
        countryCode: "FR",
        countryName: "France",
        pointOfInterestName: nil
    )

    func test_autoDetect_swapsCurrencyToDetectedCountry_whenUntouched() async {
        // Profile baseCurrency = RUB, but the device GPS lands in
        // Paris. Currency should follow auto-detect to EUR — the
        // user hasn't touched the field, so we know the RUB seed
        // was just the profile fallback.
        let geocoder = Location.GeocodingServiceMock(lookup: { _ in Self.parisAddress })
        let vm = makeVM(
            geocoding: geocoder,
            nearbyPOIs: [],
            defaultCurrencyCode: "RUB"
        )
        XCTAssertEqual(vm.draft.currencyCode, "RUB")

        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertEqual(vm.draft.currencyCode, "EUR")
        XCTAssertEqual(vm.draft.place?.countryCode, "FR")
    }

    func test_autoDetect_keepsManuallyChangedCurrency() async {
        // Same setup, but the user manually picked JPY between
        // form open and auto-detect completion. Auto-detect must
        // NOT clobber that — `JPY != RUB (profileBase)` so the
        // gate fails.
        let geocoder = Location.GeocodingServiceMock(lookup: { _ in Self.parisAddress })
        let vm = makeVM(
            geocoding: geocoder,
            nearbyPOIs: [],
            defaultCurrencyCode: "RUB"
        )
        vm.draft.currencyCode = "JPY"

        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertEqual(vm.draft.currencyCode, "JPY")
        XCTAssertEqual(vm.draft.place?.countryCode, "FR")
    }

    func test_autoDetect_keepsCurrency_whenDetectedCountryMatchesProfile() async {
        // Profile RUB + GPS resolves to a Russian address — the
        // existing currency is already correct, the swap clause
        // short-circuits because `detectedCurrency == draft.currencyCode`.
        let moscowAddress = Location.GeocodedAddress(
            formattedAddress: "Red Square, Moscow, Russia",
            cityName: "Moscow",
            countryCode: "RU",
            countryName: "Russia",
            pointOfInterestName: nil
        )
        let geocoder = Location.GeocodingServiceMock(lookup: { _ in moscowAddress })
        let vm = makeVM(
            geocoding: geocoder,
            nearbyPOIs: [],
            defaultCurrencyCode: "RUB"
        )

        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertEqual(vm.draft.currencyCode, "RUB")
        XCTAssertEqual(vm.draft.place?.countryCode, "RU")
    }

    func test_autoDetect_doesNotSwapCurrency_whenCountryUnknownToCatalog() async {
        // Geocoder returns a country code the catalog doesn't know
        // ("XX" — not a real ISO code). The lookup fails and we
        // keep the profile default rather than wiping it to
        // something nonsensical.
        let weirdAddress = Location.GeocodedAddress(
            formattedAddress: "Antarctic Research Base, Sector 9",
            cityName: nil,
            countryCode: "XX",
            countryName: "Unknown",
            pointOfInterestName: nil
        )
        let geocoder = Location.GeocodingServiceMock(lookup: { _ in weirdAddress })
        let vm = makeVM(
            geocoding: geocoder,
            nearbyPOIs: [],
            defaultCurrencyCode: "RUB"
        )

        await vm.autoDetectInitialPlaceIfNeeded()

        XCTAssertEqual(vm.draft.currencyCode, "RUB")
        XCTAssertEqual(vm.draft.place?.countryCode, "XX")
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

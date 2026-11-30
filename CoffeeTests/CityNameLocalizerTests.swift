import XCTest
@testable import Coffee

final class CityNameLocalizerTests: XCTestCase {

    private let point = Location.Coordinates(latitude: 52.52, longitude: 13.40)
    private let ru = Locale(identifier: "ru_RU")

    private final class Clock: @unchecked Sendable {
        var now = Date(timeIntervalSince1970: 1_778_587_200)
    }

    private func freshDefaults() -> UserDefaults {
        let suite = "CityNameLocalizerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func geocoder(city: String?) -> Location.GeocodingServiceMock {
        Location.GeocodingServiceMock(lookup: { _ in
            Location.GeocodedAddress(formattedAddress: "x", cityName: city)
        })
    }

    func test_name_geocodesOnceThenServesCache() async {
        let geo = geocoder(city: "Берлин")
        let localizer = GeocodedCityNameLocalizer(geocoding: geo, locale: ru, defaults: freshDefaults())

        let first = await localizer.name(forCityID: "DE:berlin", at: point)
        let second = await localizer.name(forCityID: "DE:berlin", at: point)
        XCTAssertEqual(first, "Берлин")
        XCTAssertEqual(second, "Берлин")
        XCTAssertEqual(geo.recorder.calls.count, 1)
    }

    func test_cache_survivesNewInstanceWithSameDefaults() async {
        let defaults = freshDefaults()
        _ = await GeocodedCityNameLocalizer(geocoding: geocoder(city: "Берлин"), locale: ru, defaults: defaults)
            .name(forCityID: "DE:berlin", at: point)

        let geo = geocoder(city: "other")
        let name = await GeocodedCityNameLocalizer(geocoding: geo, locale: ru, defaults: defaults)
            .name(forCityID: "DE:berlin", at: point)
        XCTAssertEqual(name, "Берлин")
        XCTAssertTrue(geo.recorder.calls.isEmpty)
    }

    func test_cache_isPerLanguage() async {
        let defaults = freshDefaults()
        _ = await GeocodedCityNameLocalizer(geocoding: geocoder(city: "Берлин"), locale: ru, defaults: defaults)
            .name(forCityID: "DE:berlin", at: point)

        let name = await GeocodedCityNameLocalizer(
            geocoding: geocoder(city: "Berlin"),
            locale: Locale(identifier: "en_US"),
            defaults: defaults
        ).name(forCityID: "DE:berlin", at: point)
        XCTAssertEqual(name, "Berlin")
    }

    func test_noLocality_returnsNilAndIsNotRetried() async {
        let geo = geocoder(city: nil)
        let localizer = GeocodedCityNameLocalizer(geocoding: geo, locale: ru, defaults: freshDefaults())

        let first = await localizer.name(forCityID: "DE:x", at: point)
        let second = await localizer.name(forCityID: "DE:x", at: point)
        XCTAssertNil(first)
        XCTAssertNil(second)
        XCTAssertEqual(geo.recorder.calls.count, 1)
    }

    func test_rateLimit_pausesThenRetries() async {
        let clock = Clock()
        let geo = Location.GeocodingServiceMock(failure: .rateLimited)
        let localizer = GeocodedCityNameLocalizer(
            geocoding: geo,
            locale: ru,
            defaults: freshDefaults(),
            clock: { clock.now }
        )

        _ = await localizer.name(forCityID: "DE:a", at: point)
        _ = await localizer.name(forCityID: "DE:b", at: point)
        XCTAssertEqual(geo.recorder.calls.count, 1, "Paused after the rate limit")

        clock.now.addTimeInterval(GeocodedCityNameLocalizer.rateLimitPause + 1)
        _ = await localizer.name(forCityID: "DE:b", at: point)
        XCTAssertEqual(geo.recorder.calls.count, 2)
    }

    func test_otherError_isNotCached() async {
        let geo = Location.GeocodingServiceMock(failure: .networkUnavailable)
        let localizer = GeocodedCityNameLocalizer(geocoding: geo, locale: ru, defaults: freshDefaults())

        _ = await localizer.name(forCityID: "DE:a", at: point)
        _ = await localizer.name(forCityID: "DE:a", at: point)
        XCTAssertEqual(geo.recorder.calls.count, 2)
    }

    // MARK: - Summary renaming

    private func city(_ id: String, _ name: String, cups: Int) -> GeoMapCity {
        GeoMapCity(
            id: id,
            name: name,
            countryCode: "DE",
            coordinates: point,
            cupsCount: cups,
            recordIDs: [],
            firstVisit: .distantPast,
            lastVisit: .distantPast
        )
    }

    func test_renamingCities_swapsNamesAndResortsTies() {
        let summary = GeoMapCitySummary(
            countryCode: "DE",
            cities: [city("DE:berlin", "Berlin", cups: 2), city("DE:hamburg", "Гамбург", cups: 2)],
            cupsCount: 4,
            unassignedCount: 0
        )
        let renamed = summary.renamingCities(["DE:berlin": "Берлин"])
        XCTAssertEqual(renamed.cities.map(\.name), ["Берлин", "Гамбург"])
        XCTAssertEqual(renamed.cupsCount, 4)
    }

    func test_renamingCities_ignoresEmptyAndUnknownIDs() {
        let summary = GeoMapCitySummary(
            countryCode: "DE",
            cities: [city("DE:berlin", "Berlin", cups: 3)],
            cupsCount: 3,
            unassignedCount: 0
        )
        XCTAssertEqual(summary.renamingCities(["DE:berlin": "", "DE:x": "Икс"]), summary)
    }
}

@MainActor
final class GeoMapTabViewModelCityNamesTests: XCTestCase {

    private struct StubLocalizer: CityNameLocalizing {
        let names: [String: String]
        func name(forCityID id: String, at coordinates: Location.Coordinates) async -> String? {
            names.first { id.hasPrefix($0.key) }?.value
        }
    }

    func test_citySummary_showsLocalizedNames() async {
        let now = Date(timeIntervalSince1970: 1_778_587_200)
        let record = Record.fixture(
            date: now.addingTimeInterval(-60),
            place: Location.Place(
                coordinates: Location.Coordinates(latitude: 52.52, longitude: 13.40),
                address: "x",
                cityName: "Berlin",
                countryCode: "DE",
                placeTypeID: "cafe"
            )
        )
        let vm = GeoMapTabViewModel(
            userID: "u1",
            registeredAt: .distantPast,
            recordRepository: RecordRepositoryMock(seed: [record], clock: { now }),
            profileCountryCode: "DE",
            cityNameLocalizer: StubLocalizer(names: ["DE:": "Берлин"]),
            clock: { now }
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }

        let start = Date()
        while vm.citySummary.cities.first?.name != "Берлин", Date().timeIntervalSince(start) < 1 {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(vm.citySummary.cities.map(\.name), ["Берлин"])
    }
}

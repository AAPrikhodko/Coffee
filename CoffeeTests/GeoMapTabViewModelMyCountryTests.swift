import XCTest
@testable import Coffee

@MainActor
final class GeoMapTabViewModelMyCountryTests: XCTestCase {

    private static let now = Date(timeIntervalSince1970: 1_778_587_200)

    private func makeVM(
        records: [Record],
        profileCountryCode: String = "",
        regionCode: String? = nil
    ) -> GeoMapTabViewModel {
        let now = Self.now
        let repo = RecordRepositoryMock(seed: records, clock: { now })
        return GeoMapTabViewModel(
            userID: "u1",
            registeredAt: Date(timeIntervalSince1970: 1_757_894_400),
            recordRepository: repo,
            profileCountryCode: profileCountryCode,
            regionCode: regionCode,
            clock: { now }
        )
    }

    private func record(city: String, country: String, lat: Double, lon: Double, hoursAgo: Double = 1) -> Record {
        Record.fixture(
            date: Self.now.addingTimeInterval(-3600 * hoursAgo),
            place: Location.Place(
                coordinates: Location.Coordinates(latitude: lat, longitude: lon),
                address: city,
                cityName: city,
                countryCode: country,
                placeTypeID: "cafe"
            )
        )
    }

    private func waitUntil(_ predicate: @escaping () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let start = Date()
        while !predicate() {
            if Date().timeIntervalSince(start) > 1 {
                XCTFail("Predicate never became true", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func test_homeCountry_fromProfile() async {
        let vm = makeVM(
            records: [
                record(city: "Tbilisi", country: "GE", lat: 41.71, lon: 44.79),
                record(city: "Moscow", country: "RU", lat: 55.75, lon: 37.62)
            ],
            profileCountryCode: "ge"
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.isLoading }

        XCTAssertEqual(vm.homeCountryCode, "GE")
        XCTAssertEqual(vm.citySummary.cities.map(\.name), ["Tbilisi"])
    }

    func test_homeCountry_emptyProfileFallsBackToMostRecordedCountry() async {
        let vm = makeVM(
            records: [
                record(city: "Tbilisi", country: "GE", lat: 41.71, lon: 44.79),
                record(city: "Moscow", country: "RU", lat: 55.75, lon: 37.62),
                record(city: "Moscow", country: "RU", lat: 55.76, lon: 37.61)
            ],
            regionCode: "US"
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.isLoading }

        XCTAssertEqual(vm.homeCountryCode, "RU")
        XCTAssertEqual(vm.citySummary.cupsCount, 2)
    }

    func test_homeCountry_noProfileNoRecordsUsesRegion() {
        let vm = makeVM(records: [], regionCode: "de")
        XCTAssertEqual(vm.homeCountryCode, "DE")
        XCTAssertTrue(vm.citySummary.cities.isEmpty)
    }

    func test_updateProfileCountryCode_retargetsCities() async {
        let vm = makeVM(
            records: [
                record(city: "Tbilisi", country: "GE", lat: 41.71, lon: 44.79),
                record(city: "Moscow", country: "RU", lat: 55.75, lon: 37.62)
            ],
            profileCountryCode: "GE"
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.isLoading }

        vm.updateProfileCountryCode("RU")
        XCTAssertEqual(vm.homeCountryCode, "RU")
        XCTAssertEqual(vm.citySummary.cities.map(\.name), ["Moscow"])
    }

    func test_presentCity_selectsCityAndListsItsRecordsNewestFirst() async {
        let old = record(city: "Tbilisi", country: "GE", lat: 41.71, lon: 44.79, hoursAgo: 5)
        let new = record(city: "Tbilisi", country: "GE", lat: 41.72, lon: 44.78, hoursAgo: 1)
        let other = record(city: "Batumi", country: "GE", lat: 41.64, lon: 41.63, hoursAgo: 2)
        let vm = makeVM(records: [old, new, other], profileCountryCode: "GE")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.isLoading }

        let tbilisi = vm.citySummary.cities.first { $0.name == "Tbilisi" }
        vm.presentCity(id: tbilisi?.id ?? "")
        XCTAssertEqual(vm.selectedCity?.id, tbilisi?.id)
        XCTAssertEqual(vm.recordsForCity(id: tbilisi?.id ?? "").map(\.id), [new.id, old.id])
    }

    func test_presentCity_unknownIDIsNoOp() {
        let vm = makeVM(records: [], profileCountryCode: "GE")
        vm.presentCity(id: "GE:nowhere")
        XCTAssertNil(vm.selectedCity)
        XCTAssertTrue(vm.recordsForCity(id: "GE:nowhere").isEmpty)
    }

    func test_deletingLastCupRemovesCity() async {
        let only = record(city: "Tbilisi", country: "GE", lat: 41.71, lon: 44.79)
        let vm = makeVM(records: [only], profileCountryCode: "GE")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.isLoading }
        let id = vm.citySummary.cities.first?.id ?? ""

        await vm.deleteRecord(only)
        await waitUntil { vm.records.isEmpty }
        XCTAssertNil(vm.city(id: id))
        XCTAssertTrue(vm.recordsForCity(id: id).isEmpty)
    }

    func test_setMode_dropsCitySheets() async {
        let vm = makeVM(records: [record(city: "Tbilisi", country: "GE", lat: 41.71, lon: 44.79)], profileCountryCode: "GE")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.isLoading }
        vm.setMode(.myCountry)
        vm.presentCity(id: vm.citySummary.cities.first?.id ?? "")
        vm.presentCityList()

        vm.setMode(.locations)
        XCTAssertNil(vm.selectedCity)
        XCTAssertFalse(vm.isCityListPresented)
    }

    func test_distinctPlacesCount_foldsNamesAndFallsBackToAddress() {
        func rec(name: String?, address: String) -> Record {
            Record.fixture(
                date: Self.now,
                place: Location.Place(
                    name: name,
                    coordinates: Location.Coordinates(latitude: 41.7, longitude: 44.8),
                    address: address,
                    cityName: "Tbilisi",
                    countryCode: "GE",
                    placeTypeID: "cafe"
                )
            )
        }
        let records = [
            rec(name: "Coffee Lab", address: "A"),
            rec(name: "coffee lab ", address: "B"),
            rec(name: nil, address: "Rustaveli 1"),
            rec(name: "  ", address: "Rustaveli 1"),
            rec(name: "Erti Kava", address: "C")
        ]
        XCTAssertEqual(GeoMapCityAggregate.distinctPlacesCount(in: records), 3)
    }

    func test_availableModes_pinsAndCountries() {
        XCTAssertEqual(GeoMapMode.available, [.locations, .countries])
    }
}

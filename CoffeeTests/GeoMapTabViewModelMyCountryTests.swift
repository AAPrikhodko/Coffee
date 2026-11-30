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

    private func record(city: String, country: String, lat: Double, lon: Double) -> Record {
        Record.fixture(
            date: Self.now.addingTimeInterval(-3600),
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

    func test_presentCity_opensRecordsSheetWithCityRecords() async {
        let a = record(city: "Tbilisi", country: "GE", lat: 41.71, lon: 44.79)
        let b = record(city: "Tbilisi", country: "GE", lat: 41.72, lon: 44.78)
        let vm = makeVM(records: [a, b], profileCountryCode: "GE")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.isLoading }

        let city = try? XCTUnwrap(vm.citySummary.cities.first)
        vm.presentCity(id: city?.id ?? "")
        XCTAssertEqual(Set(vm.recordsSheetSelection?.recordIDs ?? []), [a.id, b.id])
    }

    func test_presentCity_unknownIDIsNoOp() {
        let vm = makeVM(records: [], profileCountryCode: "GE")
        vm.presentCity(id: "GE:nowhere")
        XCTAssertNil(vm.recordsSheetSelection)
    }

    func test_availableModes_hideCountries() {
        XCTAssertEqual(GeoMapMode.available, [.locations, .myCountry])
    }
}

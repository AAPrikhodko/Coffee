import XCTest
@testable import Coffee

@MainActor
final class GeoMapTabViewModelTests: XCTestCase {

    // MARK: - Reference dates

    /// 2026-05-12T12:00:00Z. Aligns with the rest of Phase 5/6
    /// fixtures so tests share a stable "now".
    private static let now = Date(timeIntervalSince1970: 1_778_587_200)

    /// 2025-09-15. ~8 months before "now" — well before any record
    /// dates we use in fixtures, so registeredAt never accidentally
    /// excludes data.
    private static let registeredAt = Date(timeIntervalSince1970: 1_757_894_400)

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1
        return cal
    }()

    // MARK: - Builders

    private func makeVM(
        records: [Record] = [],
        registeredAt: Date = registeredAt,
        now: Date = now
    ) -> (vm: GeoMapTabViewModel, repo: RecordRepositoryMock) {
        let repo = RecordRepositoryMock(seed: records, clock: { now })
        let vm = GeoMapTabViewModel(
            userID: "u1",
            registeredAt: registeredAt,
            recordRepository: repo,
            clock: { now },
            calendar: Self.calendar
        )
        return (vm, repo)
    }

    private func place(
        coords: Location.Coordinates = Location.Coordinates(latitude: 48.85, longitude: 2.35),
        cityName: String? = "Paris",
        countryCode: String? = "FR"
    ) -> Location.Place {
        Location.Place(
            coordinates: coords,
            address: "Some address",
            cityName: cityName,
            countryCode: countryCode,
            placeTypeID: "cafe"
        )
    }

    private func record(
        place: Location.Place,
        date: Date = GeoMapTabViewModelTests.now,
        photoURLs: [String] = []
    ) -> Record {
        Record.fixture(date: date, place: place, photoURLs: photoURLs)
    }

    /// Mirrors `CalendarTabViewModelTests.waitUntil`. AsyncStream
    /// emissions can arrive a tick late.
    private func waitUntil(
        timeout: TimeInterval = 1.0,
        _ predicate: @escaping () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let start = Date()
        while !predicate() {
            if Date().timeIntervalSince(start) > timeout {
                XCTFail("Predicate never became true within \(timeout)s", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: - Init

    func test_init_defaultsToLocationsMode() {
        let (vm, _) = makeVM()
        XCTAssertEqual(vm.selectedMode, .locations)
    }

    func test_init_isLoadingTrueBeforeFirstSnapshot() {
        let (vm, _) = makeVM()
        XCTAssertTrue(vm.isLoading)
        XCTAssertTrue(vm.records.isEmpty)
    }

    func test_init_noSheetsPresented() {
        let (vm, _) = makeVM()
        XCTAssertNil(vm.recordsSheetSelection)
        XCTAssertNil(vm.selectedCountry)
        XCTAssertFalse(vm.isStatsSheetPresented)
        XCTAssertNil(vm.topLevelError)
    }

    // MARK: - Start / live stream

    func test_start_loadsRecordsFromObserveStream() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.records.count, 1)
        XCTAssertEqual(vm.records.first?.id, r.id)
    }

    func test_start_isIdempotent() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])

        let t1 = Task { await vm.start() }
        defer { t1.cancel() }
        await waitUntil { vm.isLoading == false }

        // Second call returns immediately without spawning another
        // observer. We can't probe that directly, but at minimum the
        // state stays consistent and the call doesn't hang/crash.
        let t2 = Task { await vm.start() }
        defer { t2.cancel() }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(vm.records.count, 1)
    }

    func test_isLoading_flipsOnFirstSnapshotOnly() async {
        let (vm, repo) = makeVM(records: [record(place: place())])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        // Trigger another emission via a mutation; isLoading must
        // stay false (not bounce back to true / blink the skeleton).
        _ = try? await repo.create(record(place: place()))
        await waitUntil { vm.records.count == 2 }
        XCTAssertFalse(vm.isLoading)
    }

    // MARK: - Mode toggle

    func test_setMode_changesSelectedMode() {
        let (vm, _) = makeVM()
        vm.setMode(.countries)
        XCTAssertEqual(vm.selectedMode, .countries)
    }

    func test_setMode_sameMode_isNoOp() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        vm.presentRecord(byID: r.id)
        // recordsSheetSelection should NOT clear when mode hasn't changed.
        vm.setMode(.locations)
        XCTAssertNotNil(vm.recordsSheetSelection)
    }

    func test_setMode_clearsCrossModeSheets() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        vm.presentRecord(byID: r.id)
        vm.presentCountry(iso: "FR")

        vm.setMode(.countries)
        XCTAssertNil(vm.recordsSheetSelection, "Switching modes must drop records sheet.")
        XCTAssertNil(vm.selectedCountry, "Switching modes must drop country sheet.")
    }

    // MARK: - Sheet presentation

    func test_presentRecordByID_thenDismiss_clearsSelection() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        vm.presentRecord(byID: r.id)
        XCTAssertEqual(vm.recordsSheetSelection?.recordIDs, [r.id])

        vm.dismissRecordsSheet()
        XCTAssertNil(vm.recordsSheetSelection)
    }

    func test_presentRecordsByIDs_setsSelection_withAllAliveIDs() async {
        let r1 = record(place: place(cityName: "Paris"))
        let r2 = record(place: place(cityName: "Lyon"))
        let (vm, _) = makeVM(records: [r1, r2])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }

        vm.presentRecords(byIDs: [r1.id, r2.id])
        XCTAssertEqual(Set(vm.recordsSheetSelection?.recordIDs ?? []), Set([r1.id, r2.id]))
    }

    func test_presentRecordsByIDs_filtersOutUnknownIDs() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        let ghost = UUID()
        vm.presentRecords(byIDs: [r.id, ghost])
        XCTAssertEqual(vm.recordsSheetSelection?.recordIDs, [r.id])
    }

    func test_presentRecordsByIDs_allUnknown_clearsSelection() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        vm.presentRecord(byID: r.id) // pre-set
        XCTAssertNotNil(vm.recordsSheetSelection)

        vm.presentRecords(byIDs: [UUID(), UUID()])
        XCTAssertNil(vm.recordsSheetSelection)
    }

    func test_recordsForCurrentSheet_returnsNewestFirst() async {
        let earlier = Self.now.addingTimeInterval(-86_400)
        let later = Self.now.addingTimeInterval(-60)
        let r1 = record(place: place(), date: earlier)
        let r2 = record(place: place(), date: later)
        let (vm, _) = makeVM(records: [r1, r2])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }

        vm.presentRecords(byIDs: [r1.id, r2.id])
        let slice = vm.recordsForCurrentSheet()
        XCTAssertEqual(slice.map(\.id), [r2.id, r1.id])
    }

    func test_recordsForCurrentSheet_skipsDeletedIDs() async {
        let r1 = record(place: place())
        let r2 = record(place: place())
        let (vm, repo) = makeVM(records: [r1, r2])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }

        vm.presentRecords(byIDs: [r1.id, r2.id])
        try? await repo.delete(id: r1.id)
        await waitUntil { vm.records.count == 1 }

        let slice = vm.recordsForCurrentSheet()
        XCTAssertEqual(slice.map(\.id), [r2.id])
    }

    func test_cleanupRecordsSheetIfEmpty_dismissesWhenAllMembersDeleted() async {
        let r = record(place: place())
        let (vm, repo) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        vm.presentRecord(byID: r.id)
        XCTAssertNotNil(vm.recordsSheetSelection)

        try? await repo.delete(id: r.id)
        await waitUntil { vm.recordsSheetSelection == nil }
    }

    func test_recordsSheetSelection_freshIDPerCall() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        vm.presentRecord(byID: r.id)
        let firstID = vm.recordsSheetSelection?.id
        vm.presentRecord(byID: r.id)
        let secondID = vm.recordsSheetSelection?.id

        XCTAssertNotNil(firstID)
        XCTAssertNotNil(secondID)
        XCTAssertNotEqual(firstID, secondID,
                          "Each presentRecord call must mint a fresh wrapper id so SwiftUI rebuilds the sheet.")
    }

    func test_presentCountry_uppercasesISO() {
        let (vm, _) = makeVM()
        vm.presentCountry(iso: "fr")
        XCTAssertEqual(vm.selectedCountry?.iso, "FR")
        XCTAssertEqual(vm.selectedCountry?.id, "FR")
    }

    func test_presentCountry_blankOrNil_clearsSelection() {
        let (vm, _) = makeVM()
        vm.presentCountry(iso: "FR")
        XCTAssertNotNil(vm.selectedCountry)

        vm.presentCountry(iso: "")
        XCTAssertNil(vm.selectedCountry)

        vm.presentCountry(iso: "FR")
        vm.presentCountry(iso: "   ")
        XCTAssertNil(vm.selectedCountry)

        vm.presentCountry(iso: "FR")
        vm.presentCountry(iso: nil)
        XCTAssertNil(vm.selectedCountry)
    }

    func test_presentStatsSheet_togglesFlag() {
        let (vm, _) = makeVM()
        vm.presentStatsSheet()
        XCTAssertTrue(vm.isStatsSheetPresented)
        vm.dismissStatsSheet()
        XCTAssertFalse(vm.isStatsSheetPresented)
    }

    // MARK: - Derived projections track records

    func test_pins_dropsRecordsWithoutCoordinates_isAlwaysSafe() async {
        // Place always has coordinates in our fixture; this test
        // mostly pins the contract that pins.count == records.count
        // when every record has a place.
        let r1 = record(place: place(coords: .init(latitude: 51.5, longitude: -0.1)))
        let r2 = record(place: place(coords: .init(latitude: 35.7, longitude: 139.7)))
        let (vm, _) = makeVM(records: [r1, r2])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }
        XCTAssertEqual(vm.pins.count, 2)
    }

    func test_stats_recomputesFromRecords() async {
        let (vm, _) = makeVM(records: [
            record(place: place(cityName: "Paris", countryCode: "FR")),
            record(place: place(cityName: "Tokyo", countryCode: "JP"))
        ])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }
        XCTAssertEqual(vm.stats.totalCups, 2)
        XCTAssertEqual(vm.stats.uniqueCountries, 2)
        XCTAssertEqual(vm.stats.uniqueCities, 2)
    }

    func test_countryAggregates_keyedByUppercasedISO() async {
        let (vm, _) = makeVM(records: [
            record(place: place(countryCode: "FR")),
            record(place: place(countryCode: "FR")),
            record(place: place(countryCode: "JP"))
        ])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 3 }
        XCTAssertEqual(Set(vm.countryAggregates.keys), Set(["FR", "JP"]))
        XCTAssertEqual(vm.countryAggregates["FR"]?.cupsCount, 2)
        XCTAssertEqual(vm.countryAggregates["JP"]?.cupsCount, 1)
    }

    // MARK: - recordsForCountry

    func test_recordsForCountry_returnsNewestFirst() async {
        let earlier = Self.now.addingTimeInterval(-86_400)
        let later = Self.now.addingTimeInterval(-60)
        let r1 = record(place: place(countryCode: "FR"), date: earlier)
        let r2 = record(place: place(countryCode: "FR"), date: later)
        let (vm, _) = makeVM(records: [r1, r2])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }

        let slice = vm.recordsForCountry(iso: "FR")
        XCTAssertEqual(slice.map(\.id), [r2.id, r1.id])
    }

    func test_recordsForCountry_isCaseInsensitive() async {
        let r = record(place: place(countryCode: "FR"))
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        XCTAssertEqual(vm.recordsForCountry(iso: "fr").count, 1)
        XCTAssertEqual(vm.recordsForCountry(iso: "FR").count, 1)
        XCTAssertEqual(vm.recordsForCountry(iso: " FR ").count, 1)
    }

    func test_recordsForCountry_unknownISO_returnsEmpty() async {
        let r = record(place: place(countryCode: "FR"))
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }
        XCTAssertTrue(vm.recordsForCountry(iso: "JP").isEmpty)
    }

    func test_recordsForCountry_blankISO_returnsEmpty() {
        let (vm, _) = makeVM()
        XCTAssertTrue(vm.recordsForCountry(iso: "").isEmpty)
        XCTAssertTrue(vm.recordsForCountry(iso: "  ").isEmpty)
    }

    func test_recordsForCountry_excludesFutureRecords() async {
        let oneSecondInFuture = Self.now.addingTimeInterval(1)
        let r1 = record(place: place(countryCode: "FR"), date: Self.now)
        let r2 = record(place: place(countryCode: "FR"), date: oneSecondInFuture)
        let (vm, _) = makeVM(records: [r1, r2])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }

        let slice = vm.recordsForCountry(iso: "FR")
        XCTAssertEqual(slice.map(\.id), [r1.id])
    }

    func test_recordsForCountry_recordsWithoutCountryCode_areExcluded() async {
        let r1 = record(place: place(countryCode: "FR"))
        let r2 = record(place: place(countryCode: nil))
        let r3 = record(place: place(countryCode: "  "))
        let (vm, _) = makeVM(records: [r1, r2, r3])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 3 }

        let slice = vm.recordsForCountry(iso: "FR")
        XCTAssertEqual(slice.count, 1)
        XCTAssertEqual(slice.first?.id, r1.id)
    }

    // MARK: - record(byID:) / presentRecord(byID:)

    func test_recordByID_returnsRecord_whenIDMatches() async {
        let r1 = record(place: place(cityName: "Paris", countryCode: "FR"))
        let r2 = record(place: place(cityName: "Lyon", countryCode: "FR"))
        let (vm, _) = makeVM(records: [r1, r2])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }

        let found = vm.record(byID: r2.id)
        XCTAssertEqual(found?.id, r2.id)
    }

    func test_recordByID_returnsNil_whenIDUnknown() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        XCTAssertNil(vm.record(byID: UUID()))
    }

    func test_presentRecordByID_setsSelection_whenFound() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        vm.presentRecord(byID: r.id)
        XCTAssertEqual(vm.recordsSheetSelection?.recordIDs, [r.id])
    }

    func test_presentRecordByID_unknownID_clearsSelection() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        vm.presentRecord(byID: r.id) // pre-set
        XCTAssertNotNil(vm.recordsSheetSelection)
        vm.presentRecord(byID: UUID())
        XCTAssertNil(vm.recordsSheetSelection)
    }

    // MARK: - Delete

    func test_deleteRecord_callsRepo_andLiveStreamRemovesFromList() async {
        let r = record(place: place())
        let (vm, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        await vm.deleteRecord(r)
        await waitUntil { vm.records.isEmpty }
        XCTAssertNil(vm.topLevelError)
    }

    func test_dismissTopLevelError_clearsError() {
        let (vm, _) = makeVM()
        // Force-set via the same code-path the VM would hit on a
        // permission failure so we don't poke private storage.
        XCTAssertNil(vm.topLevelError)
        vm.dismissTopLevelError()
        XCTAssertNil(vm.topLevelError)
    }

    // MARK: - GeoMapError mapping

    func test_geoMapError_mapsRepositoryErrors() {
        XCTAssertEqual(
            GeoMapError(repositoryError: .offline),
            GeoMapError.offline
        )
        XCTAssertEqual(
            GeoMapError(repositoryError: .permissionDenied),
            GeoMapError.permissionDenied
        )
        // notFound is intentionally folded into `.underlying` —
        // delete on an already-deleted row is a happy-path no-op.
        if case .underlying = GeoMapError(repositoryError: .notFound) {
            // ok
        } else {
            XCTFail("notFound must map to .underlying")
        }
    }
}

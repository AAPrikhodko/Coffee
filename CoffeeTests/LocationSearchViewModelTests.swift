import XCTest
@testable import Coffee

@MainActor
final class LocationSearchViewModelTests: XCTestCase {

    // MARK: - Helpers

    private func makeViewModel(
        service: Location.PlaceSearchService = Location.PlaceSearchServiceMock(),
        region: Location.Coordinates? = nil,
        recents: [Location.RecentPlace] = [],
        debounce: Duration = .zero
    ) -> LocationSearchViewModel {
        LocationSearchViewModel(
            searchService: service,
            regionProvider: { region },
            locale: Locale(identifier: "en_US_POSIX"),
            recentPlaces: recents,
            resultLimit: 10,
            debounce: debounce
        )
    }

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

    private static func recent(_ name: String, _ id: UUID = UUID()) -> Location.RecentPlace {
        Location.RecentPlace(
            place: Location.Place(
                id: id,
                name: name,
                coordinates: Location.Coordinates(latitude: 0, longitude: 0),
                address: "\(name) address",
                placeTypeID: "cafe"
            ),
            lastUsedAt: Date()
        )
    }

    // MARK: - Init

    func test_init_emptyState() {
        let vm = makeViewModel()
        XCTAssertEqual(vm.query, "")
        XCTAssertTrue(vm.suggestions.isEmpty)
        XCTAssertTrue(vm.recentPlaces.isEmpty)
        XCTAssertFalse(vm.isSearching)
        XCTAssertNil(vm.error)
        XCTAssertNil(vm.pickedResult)
    }

    func test_init_seedsRecents() {
        let vm = makeViewModel(recents: [Self.recent("A"), Self.recent("B")])
        XCTAssertEqual(vm.recentPlaces.count, 2)
    }

    // MARK: - Query gating

    func test_shortQuery_clearsSuggestions() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "co"
        await waitUntil { !vm.suggestions.isEmpty }
        XCTAssertFalse(vm.suggestions.isEmpty)

        vm.query = "c"
        XCTAssertTrue(vm.suggestions.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    func test_emptyQuery_clearsSuggestions() {
        let vm = makeViewModel()
        vm.query = ""
        XCTAssertTrue(vm.suggestions.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    // MARK: - Suggestions flow

    func test_search_populatesSuggestions() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "coffee"

        await waitUntil { !vm.suggestions.isEmpty }

        XCTAssertFalse(vm.suggestions.isEmpty)
        XCTAssertFalse(vm.isSearching)
        XCTAssertNil(vm.error)
        XCTAssertEqual(mock.recorder.suggestionQueries.last, "coffee")
    }

    func test_search_trimsQueryBeforeServiceCall() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "  coffee  "
        await waitUntil { !mock.recorder.suggestionQueries.isEmpty }
        XCTAssertEqual(mock.recorder.suggestionQueries.last, "coffee")
    }

    // MARK: - Error handling

    func test_search_setsErrorOnNetworkFailure() async {
        let failing = Location.PlaceSearchServiceMock(failure: .networkUnavailable)
        let vm = makeViewModel(service: failing)
        vm.query = "coffee"

        await waitUntil { vm.error != nil }

        XCTAssertEqual(vm.error, .networkUnavailable)
        XCTAssertFalse(vm.isSearching)
    }

    func test_dismissError_clearsState() async {
        let failing = Location.PlaceSearchServiceMock(failure: .rateLimited)
        let vm = makeViewModel(service: failing)
        vm.query = "coffee"
        await waitUntil { vm.error != nil }

        vm.dismissError()

        XCTAssertNil(vm.error)
    }

    // MARK: - Selection / resolve

    func test_select_resolvesAndSetsPickedResult() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "Blue Bottle"
        await waitUntil { !vm.suggestions.isEmpty }

        guard let suggestion = vm.suggestions.first else {
            XCTFail("Expected at least one suggestion")
            return
        }
        vm.select(suggestion)

        await waitUntil { vm.pickedResult != nil }

        XCTAssertNotNil(vm.pickedResult)
        XCTAssertEqual(mock.recorder.resolveTokens.last, suggestion.resolveToken)
    }

    func test_selectRecent_setsPickedResultWithoutResolve() {
        let mock = Location.PlaceSearchServiceMock()
        let recents = [Self.recent("Recent A")]
        let vm = makeViewModel(service: mock, recents: recents)

        vm.selectRecent(recents[0])

        XCTAssertNotNil(vm.pickedResult)
        XCTAssertEqual(vm.pickedResult?.title, "Recent A")
        XCTAssertTrue(mock.recorder.resolveTokens.isEmpty,
                      "selectRecent should bypass the resolve hop")
    }

    // MARK: - Retry

    func test_retry_reissuesSuggestions() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "coffee"
        await waitUntil { !vm.suggestions.isEmpty }
        let baseline = mock.recorder.suggestionQueries.count

        vm.retry()
        await waitUntil { mock.recorder.suggestionQueries.count > baseline }

        XCTAssertGreaterThan(mock.recorder.suggestionQueries.count, baseline)
    }

    // MARK: - applyRecentPlaces

    func test_applyRecentPlaces_overridesInitialList() {
        let vm = makeViewModel(recents: [Self.recent("A")])
        let updated = [Self.recent("B"), Self.recent("C")]

        vm.applyRecentPlaces(updated)

        XCTAssertEqual(vm.recentPlaces.map(\.place.name).compactMap { $0 }, ["B", "C"])
    }
}

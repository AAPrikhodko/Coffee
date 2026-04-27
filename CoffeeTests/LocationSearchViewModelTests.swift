import XCTest
@testable import Coffee

@MainActor
final class LocationSearchViewModelTests: XCTestCase {

    // MARK: - Helpers

    private func makeViewModel(
        service: Location.PlaceSearchService = Location.PlaceSearchServiceMock(),
        debounce: Duration = .zero
    ) -> LocationSearchViewModel {
        LocationSearchViewModel(
            searchService: service,
            region: nil,
            locale: Locale(identifier: "en_US_POSIX"),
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

    // MARK: - Init

    func test_init_emptyState() {
        let vm = makeViewModel()
        XCTAssertEqual(vm.query, "")
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertFalse(vm.isSearching)
        XCTAssertNil(vm.error)
        XCTAssertNil(vm.pickedResult)
    }

    // MARK: - Query gating

    func test_shortQuery_clearsResults() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "co"
        await waitUntil { !vm.results.isEmpty }
        XCTAssertFalse(vm.results.isEmpty)

        vm.query = "c"
        // Below the 2-char floor we clear synchronously without
        // hitting the service.
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    func test_emptyQuery_clearsResults() {
        let vm = makeViewModel()
        vm.query = ""
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertFalse(vm.isSearching)
    }

    // MARK: - Successful search

    func test_search_populatesResults() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "coffee"

        await waitUntil { !vm.results.isEmpty }

        XCTAssertFalse(vm.results.isEmpty)
        XCTAssertFalse(vm.isSearching)
        XCTAssertNil(vm.error)
        XCTAssertEqual(mock.recorder.queries.last, "coffee")
    }

    func test_search_trimsQueryBeforeServiceCall() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "  coffee  "
        await waitUntil { !mock.recorder.queries.isEmpty }
        XCTAssertEqual(mock.recorder.queries.last, "coffee")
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

    // MARK: - Selection

    func test_select_setsPickedResult() {
        let vm = makeViewModel()
        let result = Location.PlaceSearchServiceMock.fixtures[0]
        vm.select(result)
        XCTAssertEqual(vm.pickedResult, result)
    }

    // MARK: - Retry

    func test_retry_reissuesSearch() async {
        let mock = Location.PlaceSearchServiceMock()
        let vm = makeViewModel(service: mock)
        vm.query = "coffee"
        await waitUntil { !vm.results.isEmpty }
        let baseline = mock.recorder.queries.count

        vm.retry()
        await waitUntil { mock.recorder.queries.count > baseline }

        XCTAssertGreaterThan(mock.recorder.queries.count, baseline)
    }
}

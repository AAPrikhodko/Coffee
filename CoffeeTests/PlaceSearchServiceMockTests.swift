import XCTest
@testable import Coffee

final class PlaceSearchServiceMockTests: XCTestCase {

    func test_search_returnsFixtureMatches() async throws {
        let service = Location.PlaceSearchServiceMock()
        let results = try await service.search(
            query: "coffee",
            region: nil,
            locale: .init(identifier: "en_US_POSIX"),
            limit: 10
        )
        XCTAssertFalse(results.isEmpty)
        XCTAssertTrue(results.allSatisfy {
            $0.title.lowercased().contains("coffee") ||
            $0.subtitle.lowercased().contains("coffee")
        })
    }

    func test_search_throwsQueryTooShort() async {
        let service = Location.PlaceSearchServiceMock()
        do {
            _ = try await service.search(query: "c", region: nil, locale: .current, limit: 10)
            XCTFail("Expected queryTooShort")
        } catch let error as Location.PlaceSearchError {
            XCTAssertEqual(error, .queryTooShort)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_search_throwsConfiguredFailure() async {
        let service = Location.PlaceSearchServiceMock(failure: .rateLimited)
        do {
            _ = try await service.search(query: "coffee", region: nil, locale: .current, limit: 10)
            XCTFail("Expected rateLimited")
        } catch let error as Location.PlaceSearchError {
            XCTAssertEqual(error, .rateLimited)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_search_recordsQueries() async throws {
        let service = Location.PlaceSearchServiceMock()
        _ = try await service.search(query: "coffee", region: nil, locale: .current, limit: 10)
        _ = try await service.search(query: "tea", region: nil, locale: .current, limit: 10)
        XCTAssertEqual(service.recorder.queries, ["coffee", "tea"])
    }

    func test_search_respectsLimit() async throws {
        let service = Location.PlaceSearchServiceMock()
        let results = try await service.search(
            query: "co",
            region: nil,
            locale: .current,
            limit: 1
        )
        XCTAssertEqual(results.count, 1)
    }
}

import XCTest
@testable import Coffee

final class PlaceSearchServiceMockTests: XCTestCase {

    // MARK: - searchSuggestions

    func test_searchSuggestions_returnsFixtureMatches() async throws {
        let service = Location.PlaceSearchServiceMock()
        let suggestions = try await service.searchSuggestions(
            query: "coffee",
            region: nil,
            locale: .init(identifier: "en_US_POSIX"),
            limit: 10
        )
        XCTAssertFalse(suggestions.isEmpty)
        XCTAssertTrue(suggestions.allSatisfy {
            $0.title.lowercased().contains("coffee") ||
            $0.subtitle.lowercased().contains("coffee")
        })
    }

    func test_searchSuggestions_throwsQueryTooShort() async {
        let service = Location.PlaceSearchServiceMock()
        do {
            _ = try await service.searchSuggestions(query: "c", region: nil, locale: .current, limit: 10)
            XCTFail("Expected queryTooShort")
        } catch let error as Location.PlaceSearchError {
            XCTAssertEqual(error, .queryTooShort)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_searchSuggestions_throwsConfiguredFailure() async {
        let service = Location.PlaceSearchServiceMock(failure: .rateLimited)
        do {
            _ = try await service.searchSuggestions(query: "coffee", region: nil, locale: .current, limit: 10)
            XCTFail("Expected rateLimited")
        } catch let error as Location.PlaceSearchError {
            XCTAssertEqual(error, .rateLimited)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_searchSuggestions_recordsQueries() async throws {
        let service = Location.PlaceSearchServiceMock()
        _ = try await service.searchSuggestions(query: "coffee", region: nil, locale: .current, limit: 10)
        _ = try await service.searchSuggestions(query: "tea", region: nil, locale: .current, limit: 10)
        XCTAssertEqual(service.recorder.suggestionQueries, ["coffee", "tea"])
    }

    func test_searchSuggestions_respectsLimit() async throws {
        let service = Location.PlaceSearchServiceMock()
        let suggestions = try await service.searchSuggestions(
            query: "co",
            region: nil,
            locale: .current,
            limit: 1
        )
        XCTAssertEqual(suggestions.count, 1)
    }

    // MARK: - resolve

    func test_resolve_roundTripsSuggestionToResult() async throws {
        let service = Location.PlaceSearchServiceMock()
        let suggestions = try await service.searchSuggestions(
            query: "coffee",
            region: nil,
            locale: .current,
            limit: 1
        )
        let suggestion = try XCTUnwrap(suggestions.first)

        let resolved = try await service.resolve(suggestion: suggestion, locale: .current)

        XCTAssertEqual(resolved.title, suggestion.title)
        XCTAssertEqual(service.recorder.resolveTokens.last, suggestion.resolveToken)
    }

    func test_resolve_fallsBackToTitleMatch() async throws {
        // Synthesise a suggestion that didn't come from
        // searchSuggestions — token mismatches the cache. The
        // mock should still find the fixture by title and
        // return its result.
        let service = Location.PlaceSearchServiceMock()
        let synthetic = Location.PlaceSearchSuggestion(
            title: "Monmouth Coffee Company",
            subtitle: "London",
            resolveToken: "synthetic-token"
        )

        let resolved = try await service.resolve(suggestion: synthetic, locale: .current)

        XCTAssertEqual(resolved.cityName, "London")
    }

    func test_resolve_throwsResolveFailedForUnknownSuggestion() async {
        let service = Location.PlaceSearchServiceMock()
        let unknown = Location.PlaceSearchSuggestion(
            title: "Imaginary Place",
            subtitle: "Nowhere",
            resolveToken: "bogus"
        )
        do {
            _ = try await service.resolve(suggestion: unknown, locale: .current)
            XCTFail("Expected resolveFailed")
        } catch let error as Location.PlaceSearchError {
            XCTAssertEqual(error, .resolveFailed)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

import XCTest
@testable import Coffee

final class NearbyPOIServiceMockTests: XCTestCase {

    private static let london = Location.Coordinates(latitude: 51.5125, longitude: -0.1240)

    func test_search_recordsCallsAndReturnsLookupResults() async throws {
        let mock = Location.NearbyPOIServiceMock(lookup: { _, _ in
            [Location.NearbyPOIServiceMock.fixtures[0]]
        })
        let region = Location.BoundingBox(center: Self.london, spanMeters: 500)

        let result = try await mock.search(in: region, locale: .init(identifier: "en"), limit: 5)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(mock.recorder.calls.count, 1)
        XCTAssertEqual(mock.recorder.calls[0].limit, 5)
        XCTAssertEqual(mock.recorder.calls[0].region.center, Self.london)
    }

    func test_search_throwsConfiguredFailure() async {
        let mock = Location.NearbyPOIServiceMock(failure: .rateLimited)
        let region = Location.BoundingBox(center: Self.london, spanMeters: 500)

        do {
            _ = try await mock.search(in: region, locale: .init(identifier: "en"), limit: 5)
            XCTFail("Expected error")
        } catch let error as Location.NearbyPOIError {
            XCTAssertEqual(error, .rateLimited)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_defaultLookup_filtersByDistance() async throws {
        // Tight bounding box around London — only the London
        // fixture should land. Other fixtures (San Francisco,
        // Moscow, Paris, Kyoto) sit outside the radius.
        let mock = Location.NearbyPOIServiceMock()
        let region = Location.BoundingBox(center: Self.london, spanMeters: 1_500)

        let result = try await mock.search(in: region, locale: .init(identifier: "en"), limit: 10)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.cityName, "London")
    }

    func test_search_respectsLimit() async throws {
        // Span big enough that the default lookup falls back to
        // the global fixture pool — gives us enough rows to
        // exercise the cap.
        let mock = Location.NearbyPOIServiceMock()
        let region = Location.BoundingBox(center: Self.london, spanMeters: 200_000)

        let result = try await mock.search(in: region, locale: .init(identifier: "en"), limit: 2)

        XCTAssertLessThanOrEqual(result.count, 2)
    }
}

import XCTest
@testable import Coffee

final class CurrentLocationProviderMockTests: XCTestCase {

    func test_currentCoordinates_returnsConfiguredValue() async throws {
        let provider = Location.CurrentLocationProviderMock(
            result: { Location.Coordinates(latitude: 1, longitude: 2) }
        )
        let coords = try await provider.currentCoordinates()
        XCTAssertEqual(coords, Location.Coordinates(latitude: 1, longitude: 2))
    }

    func test_currentCoordinates_throwsConfiguredFailure() async {
        let provider = Location.CurrentLocationProviderMock(failure: .permissionDenied)
        do {
            _ = try await provider.currentCoordinates()
            XCTFail("Expected permissionDenied")
        } catch let error as Location.CurrentLocationError {
            XCTAssertEqual(error, .permissionDenied)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_currentCoordinates_recordsCount() async throws {
        let provider = Location.CurrentLocationProviderMock()
        _ = try await provider.currentCoordinates()
        _ = try await provider.currentCoordinates()
        _ = try await provider.currentCoordinates()
        XCTAssertEqual(provider.recorder.count, 3)
    }
}

import XCTest
@testable import Coffee

final class HomeFallbackCoordinatesTests: XCTestCase {

    func test_forCountry_knownCode_returnsCapital() {
        let moscow = HomeFallbackCoordinates.forCountry("RU")
        XCTAssertEqual(moscow.latitude, 55.7558, accuracy: 0.001)
        XCTAssertEqual(moscow.longitude, 37.6173, accuracy: 0.001)
    }

    func test_forCountry_lowercaseCode_normalizes() {
        let usAlpha = HomeFallbackCoordinates.forCountry("us")
        let usUpper = HomeFallbackCoordinates.forCountry("US")
        XCTAssertEqual(usAlpha.latitude, usUpper.latitude)
        XCTAssertEqual(usAlpha.longitude, usUpper.longitude)
    }

    func test_forCountry_unknownCode_returnsGlobalFallback() {
        let unknown = HomeFallbackCoordinates.forCountry("ZZ")
        XCTAssertEqual(unknown.latitude, HomeFallbackCoordinates.global.latitude)
        XCTAssertEqual(unknown.longitude, HomeFallbackCoordinates.global.longitude)
    }

    func test_forCountry_emptyCode_returnsGlobalFallback() {
        let empty = HomeFallbackCoordinates.forCountry("")
        XCTAssertEqual(empty.latitude, HomeFallbackCoordinates.global.latitude)
        XCTAssertEqual(empty.longitude, HomeFallbackCoordinates.global.longitude)
    }

    func test_global_matchesAddRecordViewModelDefault() {
        // Keeps behaviour unchanged for users without a profile country
        // — same coordinates that AddRecordViewModel ships with.
        XCTAssertEqual(HomeFallbackCoordinates.global.latitude, 51.5125, accuracy: 0.0001)
        XCTAssertEqual(HomeFallbackCoordinates.global.longitude, -0.1240, accuracy: 0.0001)
    }
}

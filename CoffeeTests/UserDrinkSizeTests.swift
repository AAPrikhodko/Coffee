import XCTest
@testable import Coffee

final class UserDrinkSizeTests: XCTestCase {

    // MARK: - Validation: bounds

    func test_validate_acceptsMinimumVolume() {
        let result = UserDrinkSize.validate(volumeML: UserDrinkSize.minVolumeML)
        guard case .success(let cleaned) = result else {
            return XCTFail("Expected success at the minimum, got \(result)")
        }
        XCTAssertEqual(cleaned, UserDrinkSize.minVolumeML)
    }

    func test_validate_acceptsMaximumVolume() {
        let result = UserDrinkSize.validate(volumeML: UserDrinkSize.maxVolumeML)
        guard case .success(let cleaned) = result else {
            return XCTFail("Expected success at the maximum, got \(result)")
        }
        XCTAssertEqual(cleaned, UserDrinkSize.maxVolumeML)
    }

    func test_validate_acceptsTypicalServing() {
        let result = UserDrinkSize.validate(volumeML: 350)
        guard case .success(let cleaned) = result else {
            return XCTFail("Expected success on a typical 350 ml input")
        }
        XCTAssertEqual(cleaned, 350)
    }

    func test_validate_rejectsZero() {
        assertFailure(
            UserDrinkSize.validate(volumeML: 0),
            equals: .volumeOutOfRange(min: UserDrinkSize.minVolumeML, max: UserDrinkSize.maxVolumeML)
        )
    }

    func test_validate_rejectsNegative() {
        assertFailure(
            UserDrinkSize.validate(volumeML: -50),
            equals: .volumeOutOfRange(min: UserDrinkSize.minVolumeML, max: UserDrinkSize.maxVolumeML)
        )
    }

    func test_validate_rejectsAboveMax() {
        assertFailure(
            UserDrinkSize.validate(volumeML: UserDrinkSize.maxVolumeML + 1),
            equals: .volumeOutOfRange(min: UserDrinkSize.minVolumeML, max: UserDrinkSize.maxVolumeML)
        )
    }

    // MARK: - Display name

    func test_displayName_isLocaleAwareAbbreviation() {
        let size = UserDrinkSize(
            id: UUID(),
            volumeML: 350,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        // We can't pin the exact string (depends on host locale),
        // but the formatter is guaranteed to include the digits.
        XCTAssertTrue(size.displayName.contains("350"))
    }

    // MARK: - Helpers

    private func assertFailure(
        _ result: Result<Int, UserDrinkSize.ValidationError>,
        equals expected: UserDrinkSize.ValidationError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch result {
        case .success(let cleaned):
            XCTFail("Expected \(expected), got success(\(cleaned))", file: file, line: line)
        case .failure(let actual):
            XCTAssertEqual(actual, expected, file: file, line: line)
        }
    }
}

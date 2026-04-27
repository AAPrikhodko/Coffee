import XCTest
@testable import Coffee

/// `UserPlaceType.validate` mirrors `UserDrinkType.validate` byte
/// for byte; this suite is therefore the place-typed twin of
/// `UserDrinkTypeTests`. We keep them as separate XCTestCase
/// classes (rather than DRY-ing into a generic helper) so a
/// future divergence in either rule set can't silently break the
/// other surface — a regression in places shouldn't masquerade
/// as a drinks failure.
final class UserPlaceTypeTests: XCTestCase {

    // MARK: - Validation: name

    func test_validate_acceptsTrimmedName() {
        let result = UserPlaceType.validate(name: "  Beach kiosk  ", emoji: "🏖️")
        guard case .success(let cleaned) = result else {
            return XCTFail("Expected success, got \(result)")
        }
        XCTAssertEqual(cleaned.name, "Beach kiosk")
    }

    func test_validate_rejectsEmptyName() {
        assertFailure(
            UserPlaceType.validate(name: "", emoji: "🏠"),
            equals: .nameEmpty
        )
    }

    func test_validate_rejectsWhitespaceOnlyName() {
        assertFailure(
            UserPlaceType.validate(name: "   ", emoji: "🏠"),
            equals: .nameEmpty
        )
    }

    func test_validate_acceptsExactly30CharacterName() {
        let name = String(repeating: "a", count: UserPlaceType.maxNameCharacters)
        let result = UserPlaceType.validate(name: name, emoji: "🏠")
        guard case .success = result else {
            return XCTFail("Expected success at exactly the limit")
        }
    }

    func test_validate_rejectsName31CharsLong() {
        let name = String(repeating: "a", count: UserPlaceType.maxNameCharacters + 1)
        assertFailure(
            UserPlaceType.validate(name: name, emoji: "🏠"),
            equals: .nameTooLong(maxCharacters: UserPlaceType.maxNameCharacters)
        )
    }

    func test_validate_trimsBeforeApplyingNameLimit() {
        let name = "   " + String(repeating: "a", count: UserPlaceType.maxNameCharacters) + "   "
        let result = UserPlaceType.validate(name: name, emoji: "🏠")
        guard case .success(let cleaned) = result else {
            return XCTFail("Expected success after trimming")
        }
        XCTAssertEqual(cleaned.name.count, UserPlaceType.maxNameCharacters)
    }

    // MARK: - Validation: emoji

    func test_validate_acceptsCommonEmoji() {
        for emoji in ["🏠", "🏢", "☕", "🍽️", "✈️", "🚆", "🌳", "🏨"] {
            let result = UserPlaceType.validate(name: "Place", emoji: emoji)
            guard case .success(let cleaned) = result else {
                return XCTFail("Expected \(emoji) to pass, got \(result)")
            }
            XCTAssertEqual(cleaned.emoji, emoji)
        }
    }

    func test_validate_rejectsAsciiLetterAsEmoji() {
        assertFailure(
            UserPlaceType.validate(name: "Place", emoji: "P"),
            equals: .emojiNotAnEmoji
        )
    }

    func test_validate_rejectsDigitAsEmoji() {
        assertFailure(
            UserPlaceType.validate(name: "Place", emoji: "1"),
            equals: .emojiNotAnEmoji
        )
    }

    func test_validate_rejectsEmptyEmoji() {
        assertFailure(
            UserPlaceType.validate(name: "Place", emoji: ""),
            equals: .emojiEmpty
        )
    }

    func test_validate_rejectsWhitespaceOnlyEmoji() {
        assertFailure(
            UserPlaceType.validate(name: "Place", emoji: "   "),
            equals: .emojiEmpty
        )
    }

    func test_validate_rejectsTwoEmojiCharacters() {
        assertFailure(
            UserPlaceType.validate(name: "Place", emoji: "🏠🏢"),
            equals: .emojiTooManyCharacters
        )
    }

    // MARK: - Helpers

    private func assertFailure(
        _ result: Result<(name: String, emoji: String), UserPlaceType.ValidationError>,
        equals expected: UserPlaceType.ValidationError,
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

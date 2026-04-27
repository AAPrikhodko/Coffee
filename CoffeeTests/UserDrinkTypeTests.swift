import XCTest
@testable import Coffee

final class UserDrinkTypeTests: XCTestCase {

    // MARK: - Validation: name

    func test_validate_acceptsTrimmedName() {
        let result = UserDrinkType.validate(name: "  Matcha Latte  ", emoji: "🍵")
        guard case .success(let cleaned) = result else {
            return XCTFail("Expected success, got \(result)")
        }
        XCTAssertEqual(cleaned.name, "Matcha Latte")
    }

    func test_validate_rejectsEmptyName() {
        assertFailure(
            UserDrinkType.validate(name: "", emoji: "☕"),
            equals: .nameEmpty
        )
    }

    func test_validate_rejectsWhitespaceOnlyName() {
        assertFailure(
            UserDrinkType.validate(name: "   ", emoji: "☕"),
            equals: .nameEmpty
        )
    }

    func test_validate_acceptsExactly30CharacterName() {
        let name = String(repeating: "a", count: UserDrinkType.maxNameCharacters)
        let result = UserDrinkType.validate(name: name, emoji: "☕")
        guard case .success = result else {
            return XCTFail("Expected success at exactly the limit")
        }
    }

    func test_validate_rejectsName31CharsLong() {
        let name = String(repeating: "a", count: UserDrinkType.maxNameCharacters + 1)
        assertFailure(
            UserDrinkType.validate(name: name, emoji: "☕"),
            equals: .nameTooLong(maxCharacters: UserDrinkType.maxNameCharacters)
        )
    }

    func test_validate_trimsBeforeApplyingNameLimit() {
        // 30 chars + leading/trailing whitespace must still pass —
        // we trim first, then count.
        let name = "   " + String(repeating: "a", count: UserDrinkType.maxNameCharacters) + "   "
        let result = UserDrinkType.validate(name: name, emoji: "☕")
        guard case .success(let cleaned) = result else {
            return XCTFail("Expected success after trimming")
        }
        XCTAssertEqual(cleaned.name.count, UserDrinkType.maxNameCharacters)
    }

    // MARK: - Validation: emoji

    func test_validate_acceptsCommonEmoji() {
        for emoji in ["☕", "🍵", "🥤", "🌱", "🍨"] {
            let result = UserDrinkType.validate(name: "Drink", emoji: emoji)
            guard case .success(let cleaned) = result else {
                return XCTFail("Expected \(emoji) to pass, got \(result)")
            }
            XCTAssertEqual(cleaned.emoji, emoji)
        }
    }

    func test_validate_rejectsAsciiLetterAsEmoji() {
        assertFailure(
            UserDrinkType.validate(name: "Drink", emoji: "M"),
            equals: .emojiNotAnEmoji
        )
    }

    func test_validate_rejectsDigitAsEmoji() {
        assertFailure(
            UserDrinkType.validate(name: "Drink", emoji: "1"),
            equals: .emojiNotAnEmoji
        )
    }

    func test_validate_rejectsEmptyEmoji() {
        assertFailure(
            UserDrinkType.validate(name: "Drink", emoji: ""),
            equals: .emojiEmpty
        )
    }

    func test_validate_rejectsWhitespaceOnlyEmoji() {
        assertFailure(
            UserDrinkType.validate(name: "Drink", emoji: "   "),
            equals: .emojiEmpty
        )
    }

    func test_validate_rejectsTwoEmojiCharacters() {
        assertFailure(
            UserDrinkType.validate(name: "Drink", emoji: "☕🍵"),
            equals: .emojiTooManyCharacters
        )
    }

    // MARK: - Helpers

    /// `Result<(name: String, emoji: String), ValidationError>` is
    /// not Equatable because tuples don't conform to `Equatable`,
    /// so we can't use `XCTAssertEqual` directly on the result. We
    /// pattern-match the failure case and compare the error
    /// payload — which IS Equatable.
    private func assertFailure(
        _ result: Result<(name: String, emoji: String), UserDrinkType.ValidationError>,
        equals expected: UserDrinkType.ValidationError,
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

import XCTest
@testable import Coffee

final class EmailValidatorTests: XCTestCase {

    func test_emptyEmail_returnsEmailEmpty() {
        XCTAssertEqual(EmailValidator.validate("").reason, .emailEmpty)
        XCTAssertEqual(EmailValidator.validate("   ").reason, .emailEmpty)
    }

    func test_malformedEmails_returnEmailMalformed() {
        let bad = ["user", "user@", "@host.com", "user@host", "user host@domain.com", "a@b"]
        for raw in bad {
            XCTAssertEqual(
                EmailValidator.validate(raw).reason,
                .emailMalformed,
                "\(raw) should be malformed"
            )
        }
    }

    func test_validEmails_passValidation() {
        let good = [
            "a@b.co",
            "Foo@Bar.COM",
            "user.name+tag@sub.domain.org",
            "андрей@почта.ру"
        ]
        for raw in good {
            XCTAssertTrue(
                EmailValidator.validate(raw).isValid,
                "\(raw) should be valid"
            )
        }
    }

    func test_normalize_lowercasesAndTrims() {
        XCTAssertEqual(EmailValidator.normalize("  Foo@Bar.COM "), "foo@bar.com")
        XCTAssertEqual(EmailValidator.normalize("abc@def.io"), "abc@def.io")
    }
}

final class PasswordValidatorTests: XCTestCase {

    func test_empty_isPasswordEmpty() {
        XCTAssertEqual(PasswordValidator.validate("").reason, .passwordEmpty)
    }

    func test_tooShort_reportsMinimum() {
        let result = PasswordValidator.validate("a1b2")
        XCTAssertEqual(result.reason, .passwordTooShort(minimum: PasswordValidator.minimumLength))
    }

    // C87 polish (#14): the hard validate gate only enforces the 6-char
    // Firebase minimum. Letter/digit composition feeds the strength meter
    // instead of blocking submit, so passwords like "12345678" or "password"
    // are accepted (server-side they exceed the 6-char floor) and surfaced as
    // "weak" via `strength(_:)`.

    func test_digitsOnlyAtLeastSix_isValid() {
        XCTAssertTrue(PasswordValidator.validate("12345678").isValid)
    }

    func test_lettersOnlyAtLeastSix_isValid() {
        XCTAssertTrue(PasswordValidator.validate("password").isValid)
    }

    func test_validPassword_passes() {
        XCTAssertTrue(PasswordValidator.validate("password1").isValid)
        XCTAssertTrue(PasswordValidator.validate("abc123").isValid)
    }

    func test_matches_comparesExactly() {
        XCTAssertTrue(PasswordValidator.matches("abc", confirmation: "abc").isValid)
        XCTAssertEqual(
            PasswordValidator.matches("abc", confirmation: "abd").reason,
            .passwordConfirmationMismatch
        )
    }

    func test_strength_scales() {
        XCTAssertEqual(PasswordValidator.strength(""), .weak)
        XCTAssertEqual(PasswordValidator.strength("short"), .weak)
        // 8+ chars but no mixed case / punctuation ⇒ fair.
        XCTAssertEqual(PasswordValidator.strength("password1"), .fair)
        // 12+ chars, no mixed case / punctuation ⇒ good.
        XCTAssertEqual(PasswordValidator.strength("password1234"), .good)
        // 12+ chars + mixed case + punctuation ⇒ strong (clamped to 3).
        XCTAssertEqual(PasswordValidator.strength("Password1234!"), .strong)
    }
}

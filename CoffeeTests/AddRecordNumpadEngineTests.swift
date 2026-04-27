import XCTest
@testable import Coffee

/// Pure-logic tests for `AddRecordNumpadEngine`. The engine is a
/// collection of static functions, so tests instantiate nothing —
/// they pin the keystroke transformations and the display formatter
/// against the rules from the C31 design doc.
final class AddRecordNumpadEngineTests: XCTestCase {

    // MARK: - fractionDigits(forCurrencyCode:)

    func test_fractionDigits_usdIsTwo() {
        XCTAssertEqual(AddRecordNumpadEngine.fractionDigits(forCurrencyCode: "USD"), 2)
    }

    func test_fractionDigits_jpyIsZero() {
        // Crucial: tapping the decimal separator must be gated for
        // 0-fraction currencies, otherwise the user can type "100."
        // and end up with garbage.
        XCTAssertEqual(AddRecordNumpadEngine.fractionDigits(forCurrencyCode: "JPY"), 0)
    }

    func test_fractionDigits_bhdIsThree() {
        // Bahraini Dinar — the only mainstream 3-digit currency.
        // Validates that we're truly reading from `NumberFormatter`
        // and not hard-coding 2.
        XCTAssertEqual(AddRecordNumpadEngine.fractionDigits(forCurrencyCode: "BHD"), 3)
    }

    // MARK: - appending(digit:to:currencyCode:)

    func test_appendingDigit_emptyText_storesDigit() {
        let result = AddRecordNumpadEngine.appending(digit: 5, to: "", currencyCode: "USD")
        XCTAssertEqual(result, "5")
    }

    func test_appendingDigit_appendsToIntegerPart() {
        let result = AddRecordNumpadEngine.appending(digit: 3, to: "12", currencyCode: "USD")
        XCTAssertEqual(result, "123")
    }

    func test_appendingDigit_replacesLeadingZero() {
        // Apple Wallet behaviour: typing "5" after "0" gives "5", not
        // "05" — leading zeros are confusing on the big amount label.
        let result = AddRecordNumpadEngine.appending(digit: 5, to: "0", currencyCode: "USD")
        XCTAssertEqual(result, "5")
    }

    func test_appendingDigit_zeroOntoZeroIsNoOp() {
        let result = AddRecordNumpadEngine.appending(digit: 0, to: "0", currencyCode: "USD")
        XCTAssertEqual(result, "0")
    }

    func test_appendingDigit_appendsToFraction() {
        let result = AddRecordNumpadEngine.appending(digit: 5, to: "1.2", currencyCode: "USD")
        XCTAssertEqual(result, "1.25")
    }

    func test_appendingDigit_rejectedAtMaxFractionForUSD() {
        let result = AddRecordNumpadEngine.appending(digit: 9, to: "3.50", currencyCode: "USD")
        XCTAssertEqual(result, "3.50", "USD allows 2 fraction digits, third must be ignored")
    }

    func test_appendingDigit_acceptsThirdFractionForBHD() {
        let result = AddRecordNumpadEngine.appending(digit: 9, to: "3.50", currencyCode: "BHD")
        XCTAssertEqual(result, "3.509")
    }

    func test_appendingDigit_rejectedAtIntegerCap() {
        let twelveDigits = String(repeating: "9", count: AddRecordNumpadEngine.maxIntegerDigits)
        let result = AddRecordNumpadEngine.appending(digit: 1, to: twelveDigits, currencyCode: "USD")
        XCTAssertEqual(result, twelveDigits)
    }

    func test_appendingDigit_outOfRangeIsNoOp() {
        XCTAssertEqual(AddRecordNumpadEngine.appending(digit: -1, to: "12", currencyCode: "USD"), "12")
        XCTAssertEqual(AddRecordNumpadEngine.appending(digit: 10, to: "12", currencyCode: "USD"), "12")
    }

    // MARK: - appendingDecimalSeparator(to:currencyCode:)

    func test_appendingSeparator_emptyText_yieldsZeroDot() {
        // We always prefix a "0" so the canonical text always parses
        // as a number — `parsePrice(".5")` would round-trip through
        // weird locale paths.
        let result = AddRecordNumpadEngine.appendingDecimalSeparator(to: "", currencyCode: "USD")
        XCTAssertEqual(result, "0.")
    }

    func test_appendingSeparator_appendsToIntegerOnlyText() {
        let result = AddRecordNumpadEngine.appendingDecimalSeparator(to: "42", currencyCode: "USD")
        XCTAssertEqual(result, "42.")
    }

    func test_appendingSeparator_secondTimeIsNoOp() {
        let result = AddRecordNumpadEngine.appendingDecimalSeparator(to: "1.2", currencyCode: "USD")
        XCTAssertEqual(result, "1.2")
    }

    func test_appendingSeparator_rejectedForJPY() {
        // 0-fraction-digit currencies must never gain a separator.
        let result = AddRecordNumpadEngine.appendingDecimalSeparator(to: "100", currencyCode: "JPY")
        XCTAssertEqual(result, "100")
    }

    // MARK: - backspaced

    func test_backspace_dropsLastCharacter() {
        XCTAssertEqual(AddRecordNumpadEngine.backspaced(text: "12"), "1")
        XCTAssertEqual(AddRecordNumpadEngine.backspaced(text: "1.2"), "1.")
        XCTAssertEqual(AddRecordNumpadEngine.backspaced(text: "1."), "1")
    }

    func test_backspace_emptyTextIsNoOp() {
        XCTAssertEqual(AddRecordNumpadEngine.backspaced(text: ""), "")
    }

    func test_backspace_singleDigit_yieldsEmpty() {
        XCTAssertEqual(AddRecordNumpadEngine.backspaced(text: "7"), "")
    }

    // MARK: - cleared

    func test_cleared_returnsEmpty() {
        XCTAssertEqual(AddRecordNumpadEngine.cleared(), "")
    }

    // MARK: - displayString(text:locale:)

    func test_display_emptyText_isZero() {
        let result = AddRecordNumpadEngine.displayString(text: "", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(result, "0")
    }

    func test_display_integerWithoutGrouping() {
        let result = AddRecordNumpadEngine.displayString(text: "42", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(result, "42")
    }

    func test_display_integerGetsGroupingSeparator_enUS() {
        let result = AddRecordNumpadEngine.displayString(text: "1234", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(result, "1,234")
    }

    func test_display_integerGetsGroupingSeparator_ruRU() {
        // ru_RU uses NBSP (U+00A0) as the grouping separator. We don't
        // care about which whitespace it is, only that it's present
        // and not a comma or dot.
        let result = AddRecordNumpadEngine.displayString(text: "1234", locale: Locale(identifier: "ru_RU"))
        XCTAssertNotEqual(result, "1234")
        XCTAssertTrue(result.contains("1") && result.contains("234"))
        XCTAssertFalse(result.contains(","), "ru_RU groups with space, not comma")
    }

    func test_display_decimalSeparator_enUS() {
        let result = AddRecordNumpadEngine.displayString(text: "1234.5", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(result, "1,234.5")
    }

    func test_display_decimalSeparator_ruRU() {
        let result = AddRecordNumpadEngine.displayString(text: "1234.5", locale: Locale(identifier: "ru_RU"))
        XCTAssertTrue(result.contains(",5"), "ru_RU uses comma as decimal separator")
        XCTAssertFalse(result.contains(".5"))
    }

    func test_display_preservesTrailingZeroes() {
        // Critical for natural typing: "1.20" must stay "1.20" while
        // the user is mid-entry. NumberFormatter would collapse it to
        // "1.2", which is why we format the integer and fraction
        // halves separately.
        let result = AddRecordNumpadEngine.displayString(text: "1.20", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(result, "1.20")
    }

    func test_display_preservesBareTrailingDot() {
        // Same intent — typing "5" then ".", should show "5." (or the
        // locale equivalent) and not silently strip back to "5".
        let result = AddRecordNumpadEngine.displayString(text: "5.", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(result, "5.")
    }

    func test_display_zeroDotEdge() {
        let result = AddRecordNumpadEngine.displayString(text: "0.", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(result, "0.")
    }
}

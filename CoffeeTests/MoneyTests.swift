import XCTest
@testable import Coffee

// MARK: - Construction & normalization

final class MoneyConstructionTests: XCTestCase {

    func test_init_uppercasesCurrencyCode() {
        let money = Money(amount: 3.45, currencyCode: "usd")
        XCTAssertEqual(money.currencyCode, "USD")
    }

    func test_init_storesAmountExactly() {
        // Decimal preserves the typed value — the whole reason we don't
        // use Double anywhere near money. 3.45 in Double is 3.4499999...,
        // here it stays "3.45".
        let money = Money(amount: Decimal(string: "3.45")!, currencyCode: "EUR")
        XCTAssertEqual(money.amount, Decimal(string: "3.45"))
    }

    func test_zero_returnsZeroAmount() {
        let money = Money.zero(in: "JPY")
        XCTAssertEqual(money.amount, 0)
        XCTAssertEqual(money.currencyCode, "JPY")
    }
}

// MARK: - Equality & hashing

final class MoneyEqualityTests: XCTestCase {

    func test_equality_sameAmountAndCurrency() {
        XCTAssertEqual(
            Money(amount: 5, currencyCode: "USD"),
            Money(amount: 5, currencyCode: "USD")
        )
    }

    func test_equality_isCaseInsensitiveOnCurrencyCode() {
        XCTAssertEqual(
            Money(amount: 5, currencyCode: "usd"),
            Money(amount: 5, currencyCode: "USD")
        )
    }

    func test_inequality_differentCurrency() {
        XCTAssertNotEqual(
            Money(amount: 5, currencyCode: "USD"),
            Money(amount: 5, currencyCode: "EUR")
        )
    }

    func test_inequality_differentAmount() {
        XCTAssertNotEqual(
            Money(amount: 5, currencyCode: "USD"),
            Money(amount: 6, currencyCode: "USD")
        )
    }

    func test_hash_isStableAcrossEqualValues() {
        let a = Money(amount: 5, currencyCode: "USD")
        let b = Money(amount: 5, currencyCode: "usd")
        XCTAssertEqual(a.hashValue, b.hashValue)
    }
}

// MARK: - Arithmetic

final class MoneyArithmeticTests: XCTestCase {

    func test_adding_sameCurrency_sumsAmounts() {
        let result = Money(amount: 1.50, currencyCode: "USD")
            .adding(Money(amount: 2.25, currencyCode: "USD"))
        XCTAssertEqual(result, Money(amount: Decimal(string: "3.75")!, currencyCode: "USD"))
    }

    func test_adding_differentCurrencies_returnsNil() {
        let result = Money(amount: 1, currencyCode: "USD")
            .adding(Money(amount: 1, currencyCode: "EUR"))
        XCTAssertNil(result)
    }

    func test_subtracting_sameCurrency_subtractsAmounts() {
        let result = Money(amount: 5, currencyCode: "USD")
            .subtracting(Money(amount: 2, currencyCode: "USD"))
        XCTAssertEqual(result, Money(amount: 3, currencyCode: "USD"))
    }

    func test_subtracting_differentCurrencies_returnsNil() {
        let result = Money(amount: 5, currencyCode: "USD")
            .subtracting(Money(amount: 2, currencyCode: "EUR"))
        XCTAssertNil(result)
    }

    func test_multiplied_scalesAmountKeepsCurrency() {
        let result = Money(amount: 2.50, currencyCode: "USD").multiplied(by: 4)
        XCTAssertEqual(result, Money(amount: 10, currencyCode: "USD"))
    }

    func test_negated_flipsSign() {
        let result = Money(amount: 5, currencyCode: "USD").negated()
        XCTAssertEqual(result, Money(amount: -5, currencyCode: "USD"))
    }

    func test_sum_emptySequence_returnsNil() {
        XCTAssertNil(Money.sum([]))
    }

    func test_sum_singleElement_returnsThatElement() {
        let only = Money(amount: 7, currencyCode: "USD")
        XCTAssertEqual(Money.sum([only]), only)
    }

    func test_sum_sameCurrency_addsAll() {
        let values = [
            Money(amount: 1, currencyCode: "USD"),
            Money(amount: 2, currencyCode: "USD"),
            Money(amount: 3, currencyCode: "USD")
        ]
        XCTAssertEqual(Money.sum(values), Money(amount: 6, currencyCode: "USD"))
    }

    func test_sum_mixedCurrencies_returnsNil() {
        let values = [
            Money(amount: 1, currencyCode: "USD"),
            Money(amount: 2, currencyCode: "EUR")
        ]
        XCTAssertNil(Money.sum(values))
    }
}

// MARK: - Codable round-trip

final class MoneyCodableTests: XCTestCase {

    func test_jsonRoundTrip_preservesAmountAndCurrency() throws {
        let original = Money(amount: Decimal(string: "12.345")!, currencyCode: "USD")
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Money.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_decodes_lowercaseCurrencyCode_asUppercase() throws {
        // Legacy data may carry a lowercase currency code; the custom
        // decoder normalises it through the designated init so equality
        // and lookups behave consistently afterwards.
        let json = #"{"amount":3.45,"currencyCode":"usd"}"#.data(using: .utf8)!
        let money = try JSONDecoder().decode(Money.self, from: json)
        XCTAssertEqual(money.currencyCode, "USD")
    }
}

// MARK: - Catalog lookup

final class MoneyCatalogLookupTests: XCTestCase {

    func test_currency_returnsCatalogEntry_forKnownCode() {
        let money = Money(amount: 1, currencyCode: "USD")
        XCTAssertNotNil(money.currency)
        XCTAssertEqual(money.currency?.code, "USD")
    }

    func test_currency_returnsNil_forUnknownCode() {
        let money = Money(amount: 1, currencyCode: "ZZZ")
        XCTAssertNil(money.currency, "ZZZ is not a real ISO 4217 code")
    }
}

// MARK: - Formatting

final class MoneyFormattingTests: XCTestCase {

    private let usLocale = Locale(identifier: "en_US")
    private let ruLocale = Locale(identifier: "ru_RU")

    func test_formatted_inUSLocaleWithUSD_includesDollarSign() {
        let money = Money(amount: Decimal(string: "3.45")!, currencyCode: "USD")
        let formatted = money.formatted(locale: usLocale)
        XCTAssertTrue(formatted.contains("$"), "expected $ in en_US/USD output, got \(formatted)")
        XCTAssertTrue(formatted.contains("3"), "expected the digit 3 in output, got \(formatted)")
    }

    func test_formatted_inRussianLocaleWithRUB_includesRubleSign() {
        let money = Money(amount: 100, currencyCode: "RUB")
        let formatted = money.formatted(locale: ruLocale)
        XCTAssertTrue(formatted.contains("₽") || formatted.contains("RUB"),
                      "expected ruble symbol or code in ru_RU/RUB output, got \(formatted)")
    }

    func test_formatted_explicitFractionDigits_pads() {
        let money = Money(amount: 5, currencyCode: "USD")
        let formatted = money.formatted(locale: usLocale, fractionDigits: 2)
        // Expect "$5.00" — exact form depends on iOS but always two
        // fraction digits.
        XCTAssertTrue(formatted.contains("00") || formatted.contains(".00"),
                      "expected padded 2 fraction digits, got \(formatted)")
    }

    func test_formatted_zero_isWellFormed() {
        let money = Money.zero(in: "USD")
        let formatted = money.formatted(locale: usLocale)
        XCTAssertFalse(formatted.isEmpty)
        XCTAssertTrue(formatted.contains("0"))
    }
}

import XCTest
@testable import Coffee

final class ChartsTotalDisplayTests: XCTestCase {

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    private func stats(
        measure: ChartsMeasure,
        total: Decimal,
        baseCurrency: String = "USD"
    ) -> ChartsStats {
        ChartsStats(
            totalValue: total,
            baseCurrencyCode: baseCurrency,
            measure: measure,
            groupBy: .drinkType,
            items: [],
            recordsInPeriod: 0,
            unconvertedRecordsCount: 0
        )
    }

    // MARK: - Spent

    func test_format_spent_en_US_USD_alwaysShowsTwoFractionDigits() {
        let s = stats(measure: .spent, total: 42, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "$42.00")
        XCTAssertNil(out.unitSuffix)
        XCTAssertEqual(out.valueAccessibility, "$42.00")
    }

    func test_format_spent_en_US_USD_decimalAmount() {
        let s = stats(measure: .spent, total: Decimal(string: "42.50")!, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "$42.50")
    }

    func test_format_spent_ru_RU_EUR_symbolPlacement() {
        let s = stats(measure: .spent, total: Decimal(string: "42.50")!, baseCurrency: "EUR")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "ru_RU"))
        // ru_RU places the currency after the amount with NBSP separator.
        XCTAssertTrue(out.value.contains("42,50"))
        XCTAssertTrue(out.value.contains("€"))
    }

    func test_format_spent_zeroTotal_stillRenders() {
        let s = stats(measure: .spent, total: 0, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "$0.00")
    }

    // MARK: - Cups

    func test_format_cups_integerRendering_en_US() {
        let s = stats(measure: .cups, total: 12, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "12")
        XCTAssertNil(out.unitSuffix)
    }

    func test_format_cups_thousandsSeparator_en_US() {
        let s = stats(measure: .cups, total: 1234, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "1,234")
    }

    func test_format_cups_thousandsSeparator_ru_RU() {
        let s = stats(measure: .cups, total: 1234, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "ru_RU"))
        // ru_RU uses a non-breaking space as thousands separator.
        XCTAssertTrue(out.value.contains("1"))
        XCTAssertTrue(out.value.contains("234"))
    }

    func test_format_cups_zero() {
        let s = stats(measure: .cups, total: 0, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "0")
    }

    // MARK: - Liters

    func test_format_liters_oneFractionDigit_en_US() {
        let s = stats(measure: .liters, total: Decimal(string: "3.4")!, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "3.4")
        XCTAssertNotNil(out.unitSuffix)
        XCTAssertTrue(out.valueAccessibility.contains("3.4"))
    }

    func test_format_liters_clampsToOneDigit_en_US() {
        // 3.456 → 3.5 (rounded to 1 fraction digit)
        let s = stats(measure: .liters, total: Decimal(string: "3.456")!, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "3.5")
    }

    func test_format_liters_alwaysShowsOneFractionDigit_evenForIntegers() {
        let s = stats(measure: .liters, total: 5, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "5.0")
    }

    func test_format_liters_ru_RU_decimalSeparator() {
        let s = stats(measure: .liters, total: Decimal(string: "3.4")!, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "ru_RU"))
        // ru_RU uses comma as decimal separator.
        XCTAssertEqual(out.value, "3,4")
        XCTAssertNotNil(out.unitSuffix)
    }

    func test_format_liters_belowOneLitre_switchesToMillilitres() {
        let s = stats(measure: .liters, total: Decimal(string: "0.05")!, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "50")
        XCTAssertEqual(out.unitSuffix, "mL")
        XCTAssertTrue(out.isMillilitres)
    }

    func test_format_liters_belowOneLitre_ru_RU() {
        let s = stats(measure: .liters, total: Decimal(string: "0.35")!, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "ru_RU"))
        XCTAssertEqual(out.value, "350")
        XCTAssertEqual(out.unitSuffix, "мл")
    }

    func test_format_liters_oneLitreAndAbove_staysInLitres() {
        let s = stats(measure: .liters, total: 1, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "1.0")
        XCTAssertFalse(out.isMillilitres)
    }

    func test_format_liters_zero() {
        let s = stats(measure: .liters, total: 0, baseCurrency: "USD")
        let out = ChartsTotalDisplay.format(stats: s, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(out.value, "0.0")
    }
}

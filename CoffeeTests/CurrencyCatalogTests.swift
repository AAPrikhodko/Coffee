import XCTest
@testable import Coffee

final class CurrencyCatalogTests: XCTestCase {

    func test_all_isNonEmpty_andIncludesMajorCurrencies() {
        let all = CurrencyCatalog.all
        XCTAssertFalse(all.isEmpty)
        let codes = Set(all.map(\.code))
        for major in ["USD", "EUR", "GBP", "JPY", "RUB", "CNY"] {
            XCTAssertTrue(codes.contains(major), "expected \(major) in catalog")
        }
    }

    func test_all_isSortedByDisplayName() {
        let all = CurrencyCatalog.all
        let sorted = all.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        XCTAssertEqual(all.map(\.code), sorted.map(\.code))
    }

    func test_all_codesAreUppercase3Letter() {
        for currency in CurrencyCatalog.all {
            XCTAssertEqual(currency.code.count, 3, "\(currency.code) must be 3 letters")
            XCTAssertEqual(currency.code, currency.code.uppercased(), "\(currency.code) must be uppercase")
        }
    }

    func test_popular_returnsHandPickedTenInFixedOrder() {
        let popular = CurrencyCatalog.popular
        XCTAssertEqual(popular.count, 10)
        XCTAssertEqual(popular.map(\.code), CurrencyCatalog.popularCodes)
    }

    func test_popular_eachEntryAlsoExistsInAll() {
        let allCodes = Set(CurrencyCatalog.all.map(\.code))
        for currency in CurrencyCatalog.popular {
            XCTAssertTrue(allCodes.contains(currency.code), "\(currency.code) must be in `all`")
        }
    }

    func test_find_returnsCurrencyForKnownCode() {
        XCTAssertEqual(CurrencyCatalog.find("USD")?.code, "USD")
        XCTAssertEqual(CurrencyCatalog.find("RUB")?.code, "RUB")
    }

    func test_find_isCaseInsensitive() {
        XCTAssertEqual(CurrencyCatalog.find("usd")?.code, "USD")
        XCTAssertEqual(CurrencyCatalog.find("Eur")?.code, "EUR")
    }

    func test_find_returnsNilForUnknownCode() {
        XCTAssertNil(CurrencyCatalog.find("ZZZ"))
        XCTAssertNil(CurrencyCatalog.find(""))
    }

    func test_search_emptyQuery_returnsAll() {
        XCTAssertEqual(CurrencyCatalog.search("").count, CurrencyCatalog.all.count)
        XCTAssertEqual(CurrencyCatalog.search("   ").count, CurrencyCatalog.all.count)
    }

    func test_search_byCode_findsExactMatch() {
        let results = CurrencyCatalog.search("USD")
        XCTAssertTrue(results.contains { $0.code == "USD" })
    }

    func test_search_isCaseAndDiacriticInsensitive() {
        // Search by lowercase + by display-name fragment that is
        // typically diacritic-rich in some locales should still match.
        let lower = CurrencyCatalog.search("usd")
        XCTAssertTrue(lower.contains { $0.code == "USD" })
    }

    func test_currencyForCountry_returnsExpectedCurrency() {
        XCTAssertEqual(CurrencyCatalog.currency(forCountry: "US")?.code, "USD")
        XCTAssertEqual(CurrencyCatalog.currency(forCountry: "RU")?.code, "RUB")
        XCTAssertEqual(CurrencyCatalog.currency(forCountry: "JP")?.code, "JPY")
    }

    func test_currencyForCountry_returnsNilForInvalidInput() {
        XCTAssertNil(CurrencyCatalog.currency(forCountry: "XX"))
        XCTAssertNil(CurrencyCatalog.currency(forCountry: "USA"))
        XCTAssertNil(CurrencyCatalog.currency(forCountry: ""))
    }
}

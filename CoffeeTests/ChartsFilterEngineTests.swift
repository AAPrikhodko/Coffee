import XCTest
@testable import Coffee

final class ChartsFilterEngineTests: XCTestCase {

    // MARK: - Helpers

    private func filter(_ kind: ChartsFilter.Kind, _ value: String) -> ChartsFilter {
        ChartsFilter(kind: kind, value: value)
    }

    // MARK: - availableGroupBys — base cases

    func test_availableGroupBys_noFilters_returnsDrinkTypeAndCountry() {
        let result = ChartsFilterEngine.availableGroupBys(activeFilters: [])
        XCTAssertEqual(result, [.drinkType, .country])
    }

    func test_availableGroupBys_drinkTypeFilter_hidesDrinkType() {
        let result = ChartsFilterEngine.availableGroupBys(
            activeFilters: [filter(.drinkType, "americano")]
        )
        XCTAssertEqual(result, [.country])
    }

    func test_availableGroupBys_countryFilter_hidesCountry_revealsCity() {
        // One country filter, no city → city becomes available.
        let result = ChartsFilterEngine.availableGroupBys(
            activeFilters: [filter(.country, "US")]
        )
        XCTAssertEqual(result, [.drinkType, .city])
    }

    func test_availableGroupBys_drinkTypeAndCountryFilters_revealsCity() {
        let result = ChartsFilterEngine.availableGroupBys(
            activeFilters: [filter(.drinkType, "latte"), filter(.country, "US")]
        )
        XCTAssertEqual(result, [.city])
    }

    func test_availableGroupBys_allThreeKinds_returnsEmpty() {
        let result = ChartsFilterEngine.availableGroupBys(
            activeFilters: [
                filter(.drinkType, "latte"),
                filter(.country, "US"),
                filter(.city, "Boston")
            ]
        )
        XCTAssertEqual(result, [])
    }

    func test_availableGroupBys_cityWithoutCountry_isNotAvailable() {
        // Edge case: filter list manually contains a city without a
        // country (impossible via UI but defendable).
        let result = ChartsFilterEngine.availableGroupBys(
            activeFilters: [filter(.city, "Boston")]
        )
        XCTAssertEqual(result, [.drinkType, .country])
    }

    func test_availableGroupBys_cityHiddenWhenCityFilterActive() {
        let result = ChartsFilterEngine.availableGroupBys(
            activeFilters: [filter(.country, "US"), filter(.city, "Boston")]
        )
        XCTAssertEqual(result, [.drinkType])
    }

    // MARK: - applyingFilter

    func test_applyingFilter_addsToEmptyList() {
        let result = ChartsFilterEngine.applyingFilter(
            filter(.country, "US"),
            to: []
        )
        XCTAssertEqual(result, [filter(.country, "US")])
    }

    func test_applyingFilter_replacesSameKindFilter() {
        let result = ChartsFilterEngine.applyingFilter(
            filter(.country, "RU"),
            to: [filter(.country, "US"), filter(.drinkType, "latte")]
        )
        // Country replaced, drinkType preserved.
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.first(where: { $0.kind == .country })?.value, "RU")
        XCTAssertTrue(result.contains(filter(.drinkType, "latte")))
    }

    func test_applyingFilter_dropsEmptyValue() {
        let result = ChartsFilterEngine.applyingFilter(
            filter(.country, "   "),
            to: []
        )
        XCTAssertEqual(result, [])
    }

    func test_applyingFilter_keepsOtherKinds() {
        let result = ChartsFilterEngine.applyingFilter(
            filter(.drinkType, "espresso"),
            to: [filter(.country, "FR")]
        )
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.contains(filter(.country, "FR")))
        XCTAssertTrue(result.contains(filter(.drinkType, "espresso")))
    }

    // MARK: - removingFilter

    func test_removingFilter_removesExactMatchOnly() {
        let result = ChartsFilterEngine.removingFilter(
            filter(.drinkType, "latte"),
            from: [filter(.drinkType, "latte"), filter(.country, "US")]
        )
        XCTAssertEqual(result, [filter(.country, "US")])
    }

    func test_removingFilter_country_cascadesIntoCity() {
        let result = ChartsFilterEngine.removingFilter(
            filter(.country, "US"),
            from: [
                filter(.country, "US"),
                filter(.city, "Boston"),
                filter(.drinkType, "espresso")
            ]
        )
        // Country gone, city dropped, drink type survives.
        XCTAssertEqual(result, [filter(.drinkType, "espresso")])
    }

    func test_removingFilter_city_doesNotCascadeIntoCountry() {
        let result = ChartsFilterEngine.removingFilter(
            filter(.city, "Boston"),
            from: [filter(.country, "US"), filter(.city, "Boston")]
        )
        XCTAssertEqual(result, [filter(.country, "US")])
    }

    func test_removingFilter_unknownFilter_isNoOp() {
        let active = [filter(.country, "US")]
        let result = ChartsFilterEngine.removingFilter(
            filter(.country, "RU"),
            from: active
        )
        XCTAssertEqual(result, active)
    }

    // MARK: - nextGroupBy

    func test_nextGroupBy_afterDrinkType_returnsCountry() {
        let next = ChartsFilterEngine.nextGroupBy(
            after: .drinkType,
            activeFilters: [filter(.drinkType, "latte")]
        )
        XCTAssertEqual(next, .country)
    }

    func test_nextGroupBy_afterCountry_returnsCity_whenSingleCountryFilterActive() {
        // **Drill-chain** rule: after Country with one country filter
        // active, City is the natural next axis (geographical
        // narrowing). Old behaviour returned `.drinkType` (allCases
        // first ≠ current); the chain now picks `.city` instead.
        let next = ChartsFilterEngine.nextGroupBy(
            after: .country,
            activeFilters: [filter(.country, "US")]
        )
        XCTAssertEqual(next, .city)
    }

    func test_nextGroupBy_afterCity_returnsNil_whenAllFiltersActive() {
        let next = ChartsFilterEngine.nextGroupBy(
            after: .city,
            activeFilters: [
                filter(.drinkType, "latte"),
                filter(.country, "US"),
                filter(.city, "Boston")
            ]
        )
        XCTAssertNil(next)
    }

    func test_nextGroupBy_afterCountry_fallsBackToDrinkType_whenCityUnavailable() {
        // City is only available with **exactly one** country filter
        // active — without a country filter, the chain's tail
        // (`.city`) is filtered out, and the fallback step picks
        // `.drinkType` (first available ≠ `.country`).
        let next = ChartsFilterEngine.nextGroupBy(
            after: .country,
            activeFilters: []
        )
        XCTAssertEqual(next, .drinkType)
    }

    func test_nextGroupBy_afterCity_fallsBackToFirstAvailable_whenChainEnd() {
        // City is the chain's tail. From there the walker steps off
        // the end → fallback path picks `.drinkType` (first
        // available ≠ `.city`).
        let next = ChartsFilterEngine.nextGroupBy(
            after: .city,
            activeFilters: []
        )
        XCTAssertEqual(next, .drinkType)
    }

    func test_nextGroupBy_afterDrinkType_returnsCountry_whenCountryFilterActive() {
        // Edge case: drink-type → next chain entry is country, but
        // the user already has a country filter applied (which
        // hides `.country`). Walker should skip past country in
        // the chain to `.city`.
        let next = ChartsFilterEngine.nextGroupBy(
            after: .drinkType,
            activeFilters: [filter(.country, "US")]
        )
        XCTAssertEqual(next, .city)
    }

    // MARK: - resolvedGroupBy

    func test_resolvedGroupBy_returnsPreferred_whenAvailable() {
        let result = ChartsFilterEngine.resolvedGroupBy(
            preferring: .drinkType,
            activeFilters: []
        )
        XCTAssertEqual(result, .drinkType)
    }

    func test_resolvedGroupBy_fallsBack_whenPreferredUnavailable() {
        let result = ChartsFilterEngine.resolvedGroupBy(
            preferring: .drinkType,
            activeFilters: [filter(.drinkType, "latte")]
        )
        XCTAssertEqual(result, .country)
    }

    func test_resolvedGroupBy_returnsNil_whenAllFiltersActive() {
        let result = ChartsFilterEngine.resolvedGroupBy(
            preferring: .drinkType,
            activeFilters: [
                filter(.drinkType, "latte"),
                filter(.country, "US"),
                filter(.city, "Boston")
            ]
        )
        XCTAssertNil(result)
    }

    // MARK: - Country uppercasing

    func test_filter_countryValue_isUppercasedAtConstruction() {
        let f = ChartsFilter(kind: .country, value: "us")
        XCTAssertEqual(f.value, "US")
    }

    func test_filter_drinkType_keepsValueAsIs() {
        let f = ChartsFilter(kind: .drinkType, value: "americano")
        XCTAssertEqual(f.value, "americano")
    }

    func test_filter_city_keepsValueAsIs() {
        let f = ChartsFilter(kind: .city, value: "São Paulo")
        XCTAssertEqual(f.value, "São Paulo")
    }
}

import XCTest
@testable import Coffee

final class FXSnapshotTests: XCTestCase {

    private let date = FXISODate.parse("2026-04-26")!
    private let fetchedAt = Date(timeIntervalSince1970: 1_745_678_400)

    private func snapshot(rates: [String: Decimal] = [
        "USD": Decimal(string: "1.0825")!,
        "GBP": Decimal(string: "0.8612")!,
        "RUB": Decimal(string: "98.42")!,
    ]) -> FXSnapshot {
        FXSnapshot(
            date: date,
            base: "EUR",
            fetchedAt: fetchedAt,
            source: "frankfurter.dev",
            rates: rates
        )
    }

    // MARK: - Initialiser normalisation

    func test_init_uppercasesBaseCurrency() {
        let s = FXSnapshot(
            date: date, base: "eur", fetchedAt: fetchedAt,
            source: "frankfurter.dev", rates: [:]
        )
        XCTAssertEqual(s.base, "EUR")
    }

    func test_init_uppercasesRateKeys() {
        let s = FXSnapshot(
            date: date, base: "EUR", fetchedAt: fetchedAt,
            source: "frankfurter.dev",
            rates: ["usd": Decimal(string: "1.08")!, "GBP": Decimal(string: "0.86")!]
        )
        XCTAssertEqual(s.rates.keys.sorted(), ["GBP", "USD"])
    }

    // MARK: - rate(for:)

    func test_rate_returnsOneForBaseCurrencyImplicitly() {
        XCTAssertEqual(snapshot().rate(for: "EUR"), 1)
    }

    func test_rate_isCaseInsensitive() {
        XCTAssertEqual(snapshot().rate(for: "usd"), Decimal(string: "1.0825"))
        XCTAssertEqual(snapshot().rate(for: "rub"), Decimal(string: "98.42"))
    }

    func test_rate_returnsNilForUnknownCurrency() {
        XCTAssertNil(snapshot().rate(for: "XYZ"))
    }

    // MARK: - convert(_:to:)

    func test_convert_betweenTwoNonBaseCurrencies() {
        let usd = Money(amount: Decimal(string: "10.00")!, currencyCode: "USD")
        let result = snapshot().convert(usd, to: "GBP")
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.currencyCode, "GBP")
        let expected = Decimal(string: "10.00")! * Decimal(string: "0.8612")! / Decimal(string: "1.0825")!
        XCTAssertEqual(result?.amount, expected)
    }

    func test_convert_fromBaseCurrencyMultipliesByTargetRate() {
        let eur = Money(amount: Decimal(string: "1.00")!, currencyCode: "EUR")
        let result = snapshot().convert(eur, to: "USD")
        XCTAssertEqual(result?.amount, Decimal(string: "1.0825"))
    }

    func test_convert_toBaseCurrencyDividesBySourceRate() {
        let usd = Money(amount: Decimal(string: "1.0825")!, currencyCode: "USD")
        let result = snapshot().convert(usd, to: "EUR")
        XCTAssertEqual(result?.amount, 1)
    }

    func test_convert_sameCurrencyReturnsAmountUnchanged() {
        let usd = Money(amount: Decimal(string: "5.00")!, currencyCode: "USD")
        let result = snapshot().convert(usd, to: "USD")
        XCTAssertEqual(result?.amount, Decimal(string: "5.00"))
        XCTAssertEqual(result?.currencyCode, "USD")
    }

    func test_convert_returnsNilWhenSourceCurrencyMissing() {
        let xyz = Money(amount: 1, currencyCode: "XYZ")
        XCTAssertNil(snapshot().convert(xyz, to: "USD"))
    }

    func test_convert_returnsNilWhenTargetCurrencyMissing() {
        let usd = Money(amount: 1, currencyCode: "USD")
        XCTAssertNil(snapshot().convert(usd, to: "XYZ"))
    }

    func test_convert_targetCurrencyIsCaseInsensitive() {
        let eur = Money(amount: 1, currencyCode: "EUR")
        XCTAssertEqual(snapshot().convert(eur, to: "usd")?.currencyCode, "USD")
    }

    // MARK: - Equatable / Hashable

    func test_snapshotsWithSameValues_areEqual() {
        XCTAssertEqual(snapshot(), snapshot())
    }

    func test_snapshotsWithDifferentRates_areNotEqual() {
        let a = snapshot(rates: ["USD": Decimal(string: "1.08")!])
        let b = snapshot(rates: ["USD": Decimal(string: "1.09")!])
        XCTAssertNotEqual(a, b)
    }

    // MARK: - Zero amounts (C108)

    func test_convert_zeroInUnknownCurrency_isZeroInTarget() {
        let converted = snapshot().convert(Money(amount: 0, currencyCode: "XYZ"), to: "USD")
        XCTAssertEqual(converted, Money(amount: 0, currencyCode: "USD"))
    }
}

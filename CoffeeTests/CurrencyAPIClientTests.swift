import XCTest
@testable import Coffee

/// Tests for `CurrencyAPIResponseParser` (pure parser) and
/// `LiveCurrencyAPIClient.fetchLatest` (URL routing + dual-CDN
/// failover). Network is stubbed via the `Fetcher` closure
/// dependency so these tests don't hit the wire.
final class CurrencyAPIClientTests: XCTestCase {

    // MARK: - Pure parser

    /// A trimmed-down fixture mirroring the real currency-api shape.
    /// The full response is ~250 keys; this exercises the relevant
    /// edge cases (active fiat / crypto / metal / deprecated /
    /// base self-reference / lower-cased keys).
    private let validJSON: Data = """
    {
      "date": "2026-05-29",
      "eur": {
        "eur": 1,
        "usd": 1.1639045,
        "gbp": 0.86634435,
        "rub": 82.478791,
        "jpy": 185.47757646,
        "btc": 0.00001592,
        "eth": 0.00058314886,
        "xau": 0.00025844779,
        "xag": 0.015395044,
        "dem": 1.95583,
        "frf": 6.55957,
        "itl": 1936.27,
        "hrk": 7.5345,
        "byr": 22816.604116,
        "ggp": 0.86634435,
        "1inch": 13.6970947,
        "aave": 0.014511854
      }
    }
    """.data(using: .utf8)!

    private let fetchedAt = Date(timeIntervalSince1970: 1_748_534_400)

    func test_parse_returnsSnapshotForWellFormedResponse() throws {
        let snapshot = try CurrencyAPIResponseParser.parse(
            data: validJSON,
            base: "EUR",
            fetchedAt: fetchedAt
        )

        XCTAssertEqual(snapshot.base, "EUR")
        XCTAssertEqual(FXSnapshotMapper.formatISODate(snapshot.date), "2026-05-29")
        XCTAssertEqual(snapshot.fetchedAt, fetchedAt)
        XCTAssertEqual(snapshot.source, "currency-api")
    }

    func test_parse_filtersOutCryptoMetalsAndDeprecatedCodes() throws {
        let snapshot = try CurrencyAPIResponseParser.parse(
            data: validJSON,
            base: "EUR",
            fetchedAt: fetchedAt
        )
        let codes = Set(snapshot.rates.keys)

        // Kept: active ISO 4217 fiat.
        XCTAssertTrue(codes.contains("USD"))
        XCTAssertTrue(codes.contains("GBP"))
        XCTAssertTrue(codes.contains("RUB"))
        XCTAssertTrue(codes.contains("JPY"))

        // Dropped: crypto, metals, pre-EUR, revalued duplicates,
        // Crown-dependencies, deprecated codes, non-ISO codes.
        for unwanted in ["BTC", "ETH", "XAU", "XAG", "DEM", "FRF", "ITL", "HRK", "BYR", "GGP", "1INCH", "AAVE"] {
            XCTAssertFalse(codes.contains(unwanted), "expected \(unwanted) to be filtered out")
        }
    }

    func test_parse_dropsBaseSelfReference() throws {
        let snapshot = try CurrencyAPIResponseParser.parse(
            data: validJSON,
            base: "EUR",
            fetchedAt: fetchedAt
        )
        XCTAssertNil(snapshot.rates["EUR"], "base self-reference should not be in rates map")
        // FXSnapshot.rate(for:) handles base specially → returns 1
        // even though it's not in the map.
        XCTAssertEqual(snapshot.rate(for: "EUR"), 1)
    }

    func test_parse_uppercasesAllRateKeys() throws {
        let snapshot = try CurrencyAPIResponseParser.parse(
            data: validJSON,
            base: "EUR",
            fetchedAt: fetchedAt
        )
        for code in snapshot.rates.keys {
            XCTAssertEqual(code, code.uppercased())
            XCTAssertTrue(code.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil)
        }
    }

    func test_parse_preservesUpstreamDecimalPrecision() throws {
        let snapshot = try CurrencyAPIResponseParser.parse(
            data: validJSON,
            base: "EUR",
            fetchedAt: fetchedAt
        )
        // RUB rate is 82.478791 in the fixture — verify we didn't drop
        // precision via a Double round-trip. Compare via Decimal-string
        // round-trip to be defensive.
        let rubRate = snapshot.rates["RUB"]
        XCTAssertEqual(rubRate, Decimal(string: "82.478791"))

        let usdRate = snapshot.rates["USD"]
        XCTAssertEqual(usdRate, Decimal(string: "1.1639045"))
    }

    func test_parse_acceptsLowercasedBase() throws {
        let snapshot = try CurrencyAPIResponseParser.parse(
            data: validJSON,
            base: "eur",
            fetchedAt: fetchedAt
        )
        XCTAssertEqual(snapshot.base, "EUR")
    }

    // MARK: - Error paths

    func test_parse_rejectsNonObjectRoot() {
        let json = "[]".data(using: .utf8)!
        XCTAssertThrowsError(try CurrencyAPIResponseParser.parse(
            data: json, base: "EUR", fetchedAt: fetchedAt
        )) { error in
            XCTAssertTrue(error is CurrencyAPIError)
        }
    }

    func test_parse_rejectsMissingDate() {
        let json = #"{"eur": {"usd": 1.16}}"#.data(using: .utf8)!
        XCTAssertThrowsError(try CurrencyAPIResponseParser.parse(
            data: json, base: "EUR", fetchedAt: fetchedAt
        )) { error in
            guard case .malformed(let path) = (error as? CurrencyAPIError) else {
                return XCTFail("expected malformed error, got \(error)")
            }
            XCTAssertEqual(path, "date")
        }
    }

    func test_parse_rejectsMalformedDate() {
        let json = #"{"date": "2026/05/29", "eur": {"usd": 1.16}}"#.data(using: .utf8)!
        XCTAssertThrowsError(try CurrencyAPIResponseParser.parse(
            data: json, base: "EUR", fetchedAt: fetchedAt
        )) { error in
            guard case .malformed(let path) = (error as? CurrencyAPIError) else {
                return XCTFail("expected malformed error, got \(error)")
            }
            XCTAssertTrue(path.contains("date"))
        }
    }

    func test_parse_rejectsMissingBaseSubobject() {
        let json = #"{"date": "2026-05-29", "usd": {"eur": 0.86}}"#.data(using: .utf8)!
        XCTAssertThrowsError(try CurrencyAPIResponseParser.parse(
            data: json, base: "EUR", fetchedAt: fetchedAt
        )) { error in
            guard case .malformed(let path) = (error as? CurrencyAPIError) else {
                return XCTFail("expected malformed error, got \(error)")
            }
            XCTAssertEqual(path, "eur")
        }
    }

    func test_parse_rejectsZeroOrNegativeRates() {
        let zero = #"{"date": "2026-05-29", "eur": {"usd": 0, "gbp": 0.86}}"#.data(using: .utf8)!
        XCTAssertThrowsError(try CurrencyAPIResponseParser.parse(
            data: zero, base: "EUR", fetchedAt: fetchedAt
        ))
        let negative = #"{"date": "2026-05-29", "eur": {"usd": -1.0, "gbp": 0.86}}"#.data(using: .utf8)!
        XCTAssertThrowsError(try CurrencyAPIResponseParser.parse(
            data: negative, base: "EUR", fetchedAt: fetchedAt
        ))
    }

    func test_parse_rejectsWhenAllRatesAreFilteredOut() {
        // Only crypto + metals → empty after filtering → malformed.
        let cryptoOnly = #"{"date": "2026-05-29", "eur": {"btc": 0.00001, "xau": 0.00025}}"#.data(using: .utf8)!
        XCTAssertThrowsError(try CurrencyAPIResponseParser.parse(
            data: cryptoOnly, base: "EUR", fetchedAt: fetchedAt
        )) { error in
            guard case .malformed(let path) = (error as? CurrencyAPIError) else {
                return XCTFail("expected malformed error, got \(error)")
            }
            XCTAssertTrue(path.contains("eur"))
        }
    }

    // MARK: - Live client routing (dual-CDN failover)

    func test_fetchLatest_usesPrimaryURLOnSuccess() async throws {
        var fetchedURLs: [URL] = []
        let client = LiveCurrencyAPIClient(
            fetcher: { url in
                fetchedURLs.append(url)
                return (self.validJSON, Self.okResponse(for: url))
            },
            now: { self.fetchedAt }
        )

        _ = try await client.fetchLatest(base: "EUR")

        XCTAssertEqual(fetchedURLs.count, 1)
        XCTAssertEqual(fetchedURLs.first?.host, "cdn.jsdelivr.net")
    }

    func test_fetchLatest_fallsBackToPagesOnPrimaryNetworkFailure() async throws {
        var fetchedURLs: [URL] = []
        let client = LiveCurrencyAPIClient(
            fetcher: { url in
                fetchedURLs.append(url)
                if url.host == "cdn.jsdelivr.net" {
                    throw URLError(.timedOut)
                }
                return (self.validJSON, Self.okResponse(for: url))
            },
            now: { self.fetchedAt }
        )

        _ = try await client.fetchLatest(base: "EUR")

        XCTAssertEqual(fetchedURLs.count, 2)
        XCTAssertEqual(fetchedURLs[0].host, "cdn.jsdelivr.net")
        XCTAssertEqual(fetchedURLs[1].host, "latest.currency-api.pages.dev")
    }

    func test_fetchLatest_throwsNetworkWhenBothEndpointsFail() async {
        let client = LiveCurrencyAPIClient(
            fetcher: { _ in throw URLError(.notConnectedToInternet) },
            now: { self.fetchedAt }
        )

        do {
            _ = try await client.fetchLatest(base: "EUR")
            XCTFail("expected network error")
        } catch CurrencyAPIError.network {
            // expected
        } catch {
            XCTFail("expected CurrencyAPIError.network, got \(error)")
        }
    }

    func test_fetchLatest_doesNotFallBackOnMalformedResponse() async {
        // Both endpoints serve identical content from the same upstream
        // — if the body is malformed at the primary, the fallback
        // would just malform again. Surface immediately.
        let badBody = "<!doctype html>".data(using: .utf8)!
        var fetchedURLs: [URL] = []
        let client = LiveCurrencyAPIClient(
            fetcher: { url in
                fetchedURLs.append(url)
                return (badBody, Self.okResponse(for: url))
            },
            now: { self.fetchedAt }
        )

        do {
            _ = try await client.fetchLatest(base: "EUR")
            XCTFail("expected malformed error")
        } catch CurrencyAPIError.malformed {
            XCTAssertEqual(fetchedURLs.count, 1, "should not retry fallback on malformed body")
        } catch {
            XCTFail("expected CurrencyAPIError.malformed, got \(error)")
        }
    }

    func test_fetchLatest_treatsNon2xxAsNetworkAndFallsBack() async throws {
        var fetchedURLs: [URL] = []
        let client = LiveCurrencyAPIClient(
            fetcher: { url in
                fetchedURLs.append(url)
                if url.host == "cdn.jsdelivr.net" {
                    return (Data(), HTTPURLResponse(
                        url: url, statusCode: 503, httpVersion: nil, headerFields: nil
                    )!)
                }
                return (self.validJSON, Self.okResponse(for: url))
            },
            now: { self.fetchedAt }
        )

        let snapshot = try await client.fetchLatest(base: "EUR")
        XCTAssertEqual(fetchedURLs.count, 2)
        XCTAssertEqual(snapshot.source, "currency-api")
    }

    // MARK: - URL builders

    func test_primaryURL_matchesCDNFormat() {
        let url = LiveCurrencyAPIClient.primaryURL(base: "EUR")
        XCTAssertEqual(url.absoluteString, "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/eur.json")
    }

    func test_fallbackURL_matchesCloudflarePagesFormat() {
        let url = LiveCurrencyAPIClient.fallbackURL(base: "EUR")
        XCTAssertEqual(url.absoluteString, "https://latest.currency-api.pages.dev/v1/currencies/eur.json")
    }

    func test_urlBuilders_lowercaseTheBase() {
        XCTAssertTrue(LiveCurrencyAPIClient.primaryURL(base: "USD").absoluteString.contains("/usd.json"))
        XCTAssertTrue(LiveCurrencyAPIClient.fallbackURL(base: "GBP").absoluteString.contains("/gbp.json"))
    }

    // MARK: - Allowlist contract

    func test_activeFiatCurrencies_includesPopularPicks() {
        // Mirrors `CurrencyCatalog.popularCodes` on the iOS side —
        // every popular code MUST be in the allowlist or the picker
        // will land on a currency that has no live rate.
        for code in ["USD", "EUR", "GBP", "JPY", "CNY", "RUB", "CHF", "CAD", "AUD", "INR"] {
            XCTAssertTrue(ActiveFiatCurrencies.codes.contains(code), "missing popular code: \(code)")
        }
    }

    func test_activeFiatCurrencies_excludesPreciousMetals() {
        for code in ["XAU", "XAG", "XPT", "XPD"] {
            XCTAssertFalse(ActiveFiatCurrencies.codes.contains(code))
        }
    }

    func test_activeFiatCurrencies_excludesPreEURDeprecated() {
        for code in ["DEM", "FRF", "ITL", "ESP", "NLG", "ATS", "BEF", "GRD"] {
            XCTAssertFalse(ActiveFiatCurrencies.codes.contains(code))
        }
    }

    func test_activeFiatCurrencies_excludesCrownDependencyVariants() {
        for code in ["GGP", "IMP", "JEP"] {
            XCTAssertFalse(ActiveFiatCurrencies.codes.contains(code))
        }
    }

    // MARK: - Helpers

    private static func okResponse(for url: URL) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
    }
}

import XCTest
@testable import Coffee

/// Unit tests for `CountryCapitalCoords.capital(for:)` (C100a.1).
///
/// The table itself is curated data — testing every entry would
/// just re-type the dictionary. Instead we assert the **contract**
/// the call sites rely on:
///
/// - Lookup is case-insensitive on the ISO key (alpha-2 may arrive
///   as `"se"` from a search result, `"SE"` from a polygon repo).
/// - Coverage includes every country that has any aggregate
///   records in the geo-stats screenshots (smoke-tested via a
///   curated must-include list).
/// - Missing-country lookup returns `nil` so the caller can
///   fall back to bbox-centroid.
/// - Coordinates fall inside well-known continental bounding
///   boxes — guards against typo'd lat/lon swaps (the most
///   common data-entry mistake).
final class CountryCapitalCoordsTests: XCTestCase {

    func test_capital_lookup_isCaseInsensitive() {
        let lower = CountryCapitalCoords.capital(for: "se")
        let upper = CountryCapitalCoords.capital(for: "SE")
        let mixed = CountryCapitalCoords.capital(for: "Se")

        XCTAssertEqual(lower, upper)
        XCTAssertEqual(upper, mixed)
        XCTAssertEqual(upper?.name, "Stockholm")
    }

    func test_capital_unknownIso_returnsNil() {
        // Western Sahara is intentionally excluded from the table
        // (disputed territory). XK (Kosovo) is included as a sanity
        // check that "non-UN-member but commonly geocoded" codes
        // are handled.
        XCTAssertNil(CountryCapitalCoords.capital(for: "EH"))
        XCTAssertNil(CountryCapitalCoords.capital(for: "ZZ"))
        XCTAssertNotNil(CountryCapitalCoords.capital(for: "XK"))
    }

    func test_capital_swedenLandsOnLand() {
        // The very bug C100a.1 is fixing: Sweden's bbox-centre is
        // in the Bothnian Bay. Stockholm's coords (~59.33N, 18.07E)
        // sit on land, well east of the country's western coast
        // and north of the southern tip.
        let capital = CountryCapitalCoords.capital(for: "SE")
        XCTAssertEqual(capital?.name, "Stockholm")
        let coords = capital?.coordinates
        XCTAssertEqual(coords?.latitude ?? 0, 59.33, accuracy: 0.5)
        XCTAssertEqual(coords?.longitude ?? 0, 18.07, accuracy: 0.5)
    }

    func test_capital_coversTopCountriesByMarket() {
        // Smoke-list of countries that absolutely must be in the
        // table — Phase 8 launch markets + every G20 + populous
        // outliers. If any of these resolve to nil, the screenshot-2
        // bug returns for that country's CTA.
        let mustHave = [
            "US", "GB", "DE", "FR", "IT", "ES", "PT", "NL", "BE",
            "SE", "NO", "DK", "FI", "PL", "CZ", "AT", "CH", "IE",
            "GR", "TR", "RU", "UA",
            "CA", "MX",
            "BR", "AR", "CL", "CO", "PE",
            "CN", "JP", "KR", "IN", "ID", "TH", "VN", "PH", "MY", "SG",
            "AU", "NZ",
            "ZA", "EG", "NG", "KE", "MA",
            "AE", "SA", "QA", "IL"
        ]
        for iso in mustHave {
            XCTAssertNotNil(
                CountryCapitalCoords.capital(for: iso),
                "Missing capital for \(iso) — screenshot-2 bug returns for that country."
            )
        }
    }

    func test_capital_coordinatesAreInValidRange() {
        // Defensive: catch any lat/lon swap (lon > 90 written as
        // lat) that would otherwise silently drop a pin in a
        // wrong hemisphere.
        for (iso, capital) in CountryCapitalCoords.table {
            XCTAssertGreaterThanOrEqual(capital.coordinates.latitude, -90, "\(iso) latitude out of range")
            XCTAssertLessThanOrEqual(capital.coordinates.latitude, 90, "\(iso) latitude out of range")
            XCTAssertGreaterThanOrEqual(capital.coordinates.longitude, -180, "\(iso) longitude out of range")
            XCTAssertLessThanOrEqual(capital.coordinates.longitude, 180, "\(iso) longitude out of range")
        }
    }

    func test_capital_continentalSanityChecks() throws {
        // A handful of "if these come out wrong something is very
        // broken" assertions. Catches lat/lon swaps and continent
        // mix-ups that pass the above range check.
        let de = try XCTUnwrap(CountryCapitalCoords.capital(for: "DE"))
        XCTAssertEqual(de.coordinates.latitude, 52, accuracy: 2)
        XCTAssertEqual(de.coordinates.longitude, 13, accuracy: 2)

        let jp = try XCTUnwrap(CountryCapitalCoords.capital(for: "JP"))
        XCTAssertEqual(jp.coordinates.latitude, 35, accuracy: 2)
        XCTAssertEqual(jp.coordinates.longitude, 140, accuracy: 2)

        let br = try XCTUnwrap(CountryCapitalCoords.capital(for: "BR"))
        XCTAssertEqual(br.coordinates.latitude, -16, accuracy: 2)
        XCTAssertEqual(br.coordinates.longitude, -48, accuracy: 2)

        let au = try XCTUnwrap(CountryCapitalCoords.capital(for: "AU"))
        XCTAssertEqual(au.coordinates.latitude, -35, accuracy: 2)
        XCTAssertEqual(au.coordinates.longitude, 149, accuracy: 2)

        let ru = try XCTUnwrap(CountryCapitalCoords.capital(for: "RU"))
        XCTAssertEqual(ru.coordinates.latitude, 56, accuracy: 2)
        XCTAssertEqual(ru.coordinates.longitude, 38, accuracy: 2)
    }
}

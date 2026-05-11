import XCTest
@testable import Coffee

final class ISOOverridesCatalogTests: XCTestCase {

    // MARK: - iso(forNaturalEarthAdmin:)

    func test_lookup_knownAdminNames_returnsExpectedISO() {
        // Sample of the documented overrides from the catalogue
        // doc-comment. Each entry pins a real-world rule.
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "Kosovo"), "XK")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "Northern Cyprus"), "CY")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "N. Cyprus"), "CY")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "Somaliland"), "SO")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "Western Sahara"), "EH")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "W. Sahara"), "EH")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "Taiwan"), "TW")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "France"), "FR")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "Norway"), "NO")
        // Renamed pre-2018 / current spelling — both must resolve.
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "Swaziland"), "SZ")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "eSwatini"), "SZ")
    }

    func test_lookup_caseInsensitive() {
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "kosovo"), "XK")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "KOSOVO"), "XK")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "kOsOvO"), "XK")
    }

    func test_lookup_trimsWhitespace() {
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "  Kosovo  "), "XK")
        XCTAssertEqual(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "\nTaiwan\t"), "TW")
    }

    func test_lookup_unknownName_returnsNil() {
        XCTAssertNil(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "Atlantis"))
        XCTAssertNil(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "United States"))
    }

    func test_lookup_emptyOrWhitespace_returnsNil() {
        XCTAssertNil(ISOOverridesCatalog.iso(forNaturalEarthAdmin: ""))
        XCTAssertNil(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "   "))
        XCTAssertNil(ISOOverridesCatalog.iso(forNaturalEarthAdmin: "\n\t"))
    }

    // MARK: - resolveISO(rawISO:admin:)

    func test_resolve_validISO_returnsUppercased() {
        XCTAssertEqual(ISOOverridesCatalog.resolveISO(rawISO: "DE", admin: nil), "DE")
        XCTAssertEqual(ISOOverridesCatalog.resolveISO(rawISO: "de", admin: nil), "DE")
        XCTAssertEqual(ISOOverridesCatalog.resolveISO(rawISO: "Jp", admin: "Japan"), "JP")
    }

    func test_resolve_invalidISOLength_fallsThroughToAdmin() {
        // Three-letter "USA" — not alpha-2; should try admin lookup.
        // "United States" isn't in overrides → nil.
        XCTAssertNil(ISOOverridesCatalog.resolveISO(rawISO: "USA", admin: "United States"))
        // Three-letter that *does* have an override via admin name.
        XCTAssertEqual(
            ISOOverridesCatalog.resolveISO(rawISO: "TWN", admin: "Taiwan"),
            "TW"
        )
    }

    func test_resolve_minus99_fallsThroughToAdminOverride() {
        XCTAssertEqual(
            ISOOverridesCatalog.resolveISO(rawISO: "-99", admin: "Kosovo"),
            "XK"
        )
        XCTAssertEqual(
            ISOOverridesCatalog.resolveISO(rawISO: "-99", admin: "Western Sahara"),
            "EH"
        )
    }

    func test_resolve_emptyRawISO_fallsThroughToAdmin() {
        XCTAssertEqual(
            ISOOverridesCatalog.resolveISO(rawISO: "", admin: "Kosovo"),
            "XK"
        )
        XCTAssertEqual(
            ISOOverridesCatalog.resolveISO(rawISO: "  ", admin: "Kosovo"),
            "XK"
        )
    }

    func test_resolve_nilRawISO_fallsThroughToAdmin() {
        XCTAssertEqual(
            ISOOverridesCatalog.resolveISO(rawISO: nil, admin: "Taiwan"),
            "TW"
        )
    }

    func test_resolve_minus99_unknownAdmin_returnsNil() {
        XCTAssertNil(
            ISOOverridesCatalog.resolveISO(rawISO: "-99", admin: "Atlantis")
        )
    }

    func test_resolve_minus99_nilAdmin_returnsNil() {
        XCTAssertNil(
            ISOOverridesCatalog.resolveISO(rawISO: "-99", admin: nil)
        )
    }

    func test_resolve_isoWithDigits_isInvalid_fallsThrough() {
        // "1A" matches the count==2 check but allSatisfy(isLetter)
        // rejects it → falls through to admin (nil here → nil result).
        XCTAssertNil(
            ISOOverridesCatalog.resolveISO(rawISO: "1A", admin: nil)
        )
    }
}

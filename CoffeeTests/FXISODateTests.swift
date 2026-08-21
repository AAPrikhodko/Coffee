import XCTest
@testable import Coffee

final class FXISODateTests: XCTestCase {

    func test_parse_acceptsWellFormedDate() {
        XCTAssertNotNil(FXISODate.parse("2026-04-26"))
    }

    func test_parse_anchorsAtMidnightUTC() throws {
        let parsed = try XCTUnwrap(FXISODate.parse("2026-04-26"))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: parsed
        )
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 4)
        XCTAssertEqual(components.day, 26)
        XCTAssertEqual(components.hour, 0)
        XCTAssertEqual(components.minute, 0)
        XCTAssertEqual(components.second, 0)
    }

    /// `DateFormatter` is lenient enough to read `"26-04-2026"` as
    /// year 26; the regex pre-filter is what stops it.
    func test_parse_rejectsMalformedStrings() {
        XCTAssertNil(FXISODate.parse("26-04-2026"))
        XCTAssertNil(FXISODate.parse("2026/04/26"))
        XCTAssertNil(FXISODate.parse("2026-4-26"))
        XCTAssertNil(FXISODate.parse(""))
    }

    func test_format_roundTripsThroughParse() throws {
        let original = "2026-04-26"
        let parsed = try XCTUnwrap(FXISODate.parse(original))
        XCTAssertEqual(FXISODate.format(parsed), original)
    }
}

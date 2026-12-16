import XCTest
@testable import Coffee

final class HomeMemberSinceFormatterTests: XCTestCase {

    /// April 26, 2026, 12:00 UTC. Pinning a UTC instant + a UTC
    /// calendar in each test removes the daylight-saving / timezone
    /// dance that would otherwise turn "April 2026" into "March 2026"
    /// for users west of GMT around the end of a month.
    private static let april2026: Date = {
        var components = DateComponents()
        components.year = 2026
        components.month = 4
        components.day = 26
        components.hour = 12
        components.timeZone = TimeZone(identifier: "UTC")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: components)!
    }()

    func test_format_englishUS_widesMonthAndYear() {
        let result = HomeMemberSinceFormatter.format(
            Self.april2026,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(result, "April 2026")
    }

    /// 2026-12-16: every use reads "с …", so the month is genitive
    /// ("С нами с апреля 2026"), with no "г.".
    func test_format_russian_isGenitive() {
        let result = HomeMemberSinceFormatter.format(
            Self.april2026,
            locale: Locale(identifier: "ru_RU")
        )
        XCTAssertEqual(result, "апреля 2026")
    }

    func test_format_isStable_acrossInvocations() {
        // Same input → same output. Formatter must be deterministic
        // so the home identity row doesn't flicker on re-render.
        let a = HomeMemberSinceFormatter.format(
            Self.april2026,
            locale: Locale(identifier: "en_US")
        )
        let b = HomeMemberSinceFormatter.format(
            Self.april2026,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(a, b)
    }

    func test_format_omitsTimeAndDay() {
        // The home card surfaces motherhood ("Member since April
        // 2026"), not a precise timestamp. Make sure the formatter
        // never bleeds a day-of-month or a time component into the
        // string regardless of locale defaults. We can't simply
        // search for "26" because "2026" also contains it; instead
        // we assert the *exact* en_US output and that no separator
        // characters indicating time leak in.
        let result = HomeMemberSinceFormatter.format(
            Self.april2026,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(result, "April 2026")
        XCTAssertFalse(result.contains(":"))
        XCTAssertFalse(result.contains(","))
    }
}

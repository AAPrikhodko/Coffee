import XCTest
@testable import Coffee

final class ReviewRequestTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 24 * 60 * 60) }

    private func asks(
        cups: Int = 10,
        firstSaved: Double? = 7,
        version: String? = "1.0 (4)",
        last: ReviewRequestHistory? = nil
    ) -> Bool {
        ReviewRequestPolicy.shouldAsk(
            cups: cups, firstSavedAt: firstSaved.map(daysAgo),
            version: version, last: last, now: now
        )
    }

    func test_asksAfterTenCupsAndAWeek() {
        XCTAssertTrue(asks())
        XCTAssertFalse(asks(cups: 9))
        XCTAssertFalse(asks(firstSaved: 6.9))
        XCTAssertFalse(asks(firstSaved: nil))
        XCTAssertFalse(asks(version: nil))
    }

    func test_manyCupsOnTheFirstDay_areNotEnough() {
        XCTAssertFalse(asks(cups: 40, firstSaved: 0))
    }

    func test_asksAgainOnlyInANewVersionAndAfterFourMonths() {
        XCTAssertFalse(asks(last: .init(version: "1.0 (4)", askedAt: daysAgo(400))))
        XCTAssertFalse(asks(last: .init(version: "1.0 (3)", askedAt: daysAgo(119))))
        XCTAssertTrue(asks(last: .init(version: "1.0 (3)", askedAt: daysAgo(120))))
    }

    func test_store_remembersTheRequest() throws {
        let name = "ReviewRequestTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ReviewRequestStore(defaults: defaults)
        XCTAssertNil(store.load())
        let asked = ReviewRequestHistory(version: "1.0 (4)", askedAt: now)
        store.save(asked)
        XCTAssertEqual(store.load(), asked)
    }
}

import XCTest
@testable import Coffee

final class AchievementSummaryTests: XCTestCase {

    private let progresses: [AchievementProgress] = [
        .init(id: .newcomer, current: 1, target: 1),
        .init(id: .experimenter, current: 3, target: 5),
        .init(id: .morningPerson, current: 20, target: 20),
        .init(id: .drinkLover, current: 12, target: 20),
        .init(id: .streakKeeper, current: 10, target: 10),
        .init(id: .bigSpender, current: 30, target: 60),
        .init(id: .explorer, current: 10, target: 10),
        .init(id: .traveller, current: 1, target: 3),
    ]

    func testCountsAndShowsTheLastThreeEarned() {
        let summary = AchievementSummary(progresses: progresses, celebratedIDs: [])
        XCTAssertEqual(summary.earnedCount, 4)
        XCTAssertEqual(summary.total, 8)
        XCTAssertEqual(summary.fraction, 0.5, accuracy: 0.0001)
        XCTAssertEqual(summary.badgeIDs, [.morningPerson, .streakKeeper, .explorer])
        XCTAssertTrue(summary.badgesAreEarned)
    }

    func testCelebratedCountsAsEarned() {
        let summary = AchievementSummary(progresses: progresses, celebratedIDs: ["traveller"])
        XCTAssertEqual(summary.earnedCount, 5)
        XCTAssertEqual(summary.badgeIDs.last, .traveller)
    }

    func testWithNothingEarnedShowsTheClosestLocked() {
        let locked: [AchievementProgress] = [
            .init(id: .newcomer, current: 0, target: 1),
            .init(id: .experimenter, current: 4, target: 5),
            .init(id: .drinkLover, current: 2, target: 20),
            .init(id: .explorer, current: 5, target: 10),
        ]
        let summary = AchievementSummary(progresses: locked, celebratedIDs: [])
        XCTAssertEqual(summary.earnedCount, 0)
        XCTAssertFalse(summary.badgesAreEarned)
        XCTAssertEqual(summary.badgeIDs, [.experimenter, .explorer, .drinkLover])
    }

    func testNewUntilSeen() {
        let summary = AchievementSummary(progresses: progresses, celebratedIDs: [])
        XCTAssertTrue(summary.hasNew(seen: []))
        let seen = AchievementSummary.seenSet(from: summary.seenValue)
        XCTAssertFalse(summary.hasNew(seen: seen))
        let more = AchievementSummary(progresses: progresses, celebratedIDs: ["traveller"])
        XCTAssertTrue(more.hasNew(seen: seen))
        XCTAssertEqual(AchievementSummary.seenSet(from: nil), [])
    }
}

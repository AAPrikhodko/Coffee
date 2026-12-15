import XCTest
@testable import Coffee

/// Home's Awards window (2026-12-15).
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

    func testThreeLatestEarnedAndTheClosestLocked() {
        let summary = AchievementSummary(progresses: progresses, celebratedIDs: [])
        XCTAssertEqual(summary.earnedCount, 4)
        XCTAssertEqual(summary.total, 8)
        XCTAssertEqual(summary.slots.map(\.id), [.morningPerson, .streakKeeper, .explorer, .experimenter])
        XCTAssertEqual(summary.slots.map(\.isEarned), [true, true, true, false])
        XCTAssertEqual(summary.slots[3].fraction, 0.6, accuracy: 0.0001)
    }

    func testCelebratedCountsAsEarned() {
        let summary = AchievementSummary(progresses: progresses, celebratedIDs: ["traveller"])
        XCTAssertEqual(summary.earnedCount, 5)
        XCTAssertEqual(summary.slots.filter(\.isEarned).last?.id, .traveller)
    }

    func testFewEarnedAreTopedUpWithLocked() {
        let some: [AchievementProgress] = [
            .init(id: .newcomer, current: 1, target: 1),
            .init(id: .experimenter, current: 4, target: 5),
            .init(id: .drinkLover, current: 2, target: 20),
            .init(id: .explorer, current: 5, target: 10),
            .init(id: .traveller, current: 0, target: 3),
        ]
        let summary = AchievementSummary(progresses: some, celebratedIDs: [])
        XCTAssertEqual(summary.slots.map(\.id), [.newcomer, .experimenter, .explorer, .drinkLover])
        XCTAssertEqual(summary.slots.count, AchievementSummary.slotCount)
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

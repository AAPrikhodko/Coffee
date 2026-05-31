import XCTest
@testable import Coffee

/// C90.b — pure-core coverage for the sticky-earned ordering helper
/// `Array.sortedEarnedFirst(celebratedIDs:)` used by
/// `AchievementStripView` and `AllAchievementsView`.
///
/// Why this matters
/// ----------------
///
/// Phase 8.5 issue #19 surfaced a visual mismatch between
/// `AchievementDetailSheet` (which has always used
/// `progress.isUnlocked || wasCelebrated`) and the strip / grid (which
/// only checked `progress.isUnlocked`). After the user celebrated
/// `bigSpender` and then deleted the most expensive records, the
/// detail sheet still rendered "Earned" but the strip slot reverted
/// to the locked outline — confusing because tapping the locked slot
/// opened a sheet that announced the achievement as unlocked.
///
/// The fix threads `celebratedIDs` from `HomeViewModel.celebratedIDs`
/// (already populated by `UnlockEventStore.loadCelebratedIDs(for:)`)
/// down to the strip and grid. The new helper here groups items by
/// the same `progress.isUnlocked || celebratedIDs.contains(id)`
/// predicate the views render against, so a sticky-celebrated id
/// stays in the visually-earned cluster at the head of the row even
/// when live criteria have slipped.
final class AchievementStickyEarnedTests: XCTestCase {

    // MARK: - Helpers

    private func progress(_ id: AchievementID, current: Int, target: Int) -> AchievementProgress {
        AchievementProgress(id: id, current: current, target: target)
    }

    /// Order-preserving hand-rolled fixture: newcomer (unlocked),
    /// experimenter (locked, partial), bigSpender (locked, partial,
    /// but historically celebrated), drinkLover (locked, zero).
    /// Matches the on-device shape after the user deletes their
    /// most expensive cup post-celebration.
    private func mixedFixture() -> [AchievementProgress] {
        [
            progress(.newcomer, current: 1, target: 1),
            progress(.experimenter, current: 3, target: 5),
            progress(.bigSpender, current: 5, target: 60),
            progress(.drinkLover, current: 0, target: 20)
        ]
    }

    // MARK: - sortedEarnedFirst

    func test_sortedEarnedFirst_emptyCelebratedSet_fallsBackToUnlockedFirst() {
        let input = mixedFixture()
        let sorted = input.sortedEarnedFirst(celebratedIDs: [])
        XCTAssertEqual(
            sorted.map(\.id),
            [.newcomer, .experimenter, .bigSpender, .drinkLover],
            "Empty celebratedIDs must yield the same order as sortedUnlockedFirst — only `newcomer` is currently unlocked, the rest preserve catalog order in the locked tail."
        )
    }

    func test_sortedEarnedFirst_celebratedButNotCurrentlyUnlocked_movesToEarnedHead() {
        let input = mixedFixture()
        let sorted = input.sortedEarnedFirst(
            celebratedIDs: [AchievementID.bigSpender.rawValue]
        )
        XCTAssertEqual(
            sorted.map(\.id),
            [.newcomer, .bigSpender, .experimenter, .drinkLover],
            "bigSpender must promote into the earned cluster at the head even though `progress.isUnlocked == false` — that's the whole point of sticky-earned."
        )
    }

    func test_sortedEarnedFirst_preservesInputOrderWithinEarnedCluster() {
        // Build a pathological case where catalog order in the
        // input is `[experimenter, newcomer]` (not the canonical
        // catalog order). Both are unlocked. The helper must
        // preserve the input's within-group sequence.
        let input = [
            progress(.experimenter, current: 5, target: 5),
            progress(.newcomer, current: 1, target: 1),
            progress(.drinkLover, current: 0, target: 20)
        ]
        let sorted = input.sortedEarnedFirst(
            celebratedIDs: [AchievementID.experimenter.rawValue]
        )
        XCTAssertEqual(
            sorted.map(\.id),
            [.experimenter, .newcomer, .drinkLover],
            "Within-group sequence must be the input's order, not catalog order — Swift `filter(_:)` is documented as order-preserving and the helper relies on that."
        )
    }

    func test_sortedEarnedFirst_celebratedAndUnlockedIDsBothCount() {
        // newcomer is unlocked, bigSpender is celebrated. Both
        // must end up in the earned cluster, in their input order.
        let input = mixedFixture()
        let sorted = input.sortedEarnedFirst(
            celebratedIDs: [AchievementID.bigSpender.rawValue]
        )
        let earnedIDs = sorted.prefix(2).map(\.id)
        XCTAssertEqual(earnedIDs, [.newcomer, .bigSpender])

        let lockedIDs = sorted.suffix(2).map(\.id)
        XCTAssertEqual(lockedIDs, [.experimenter, .drinkLover])
    }

    func test_sortedEarnedFirst_celebratedIDForAlreadyUnlockedItem_isNoOp() {
        // newcomer is currently unlocked AND celebrated. Should
        // appear in the earned cluster exactly once (no double-count
        // / reshuffle).
        let input = mixedFixture()
        let sorted = input.sortedEarnedFirst(
            celebratedIDs: [AchievementID.newcomer.rawValue]
        )
        XCTAssertEqual(
            sorted.map(\.id),
            [.newcomer, .experimenter, .bigSpender, .drinkLover],
            "Celebrating an already-unlocked id must not alter the resulting order."
        )
    }

    func test_sortedEarnedFirst_unknownCelebratedID_isIgnoredGracefully() {
        // Stale celebratedIDs (from a prior schema, or a manual
        // QA entry) referencing an id not present in `progresses`
        // must not crash or break sorting.
        let input = mixedFixture()
        let sorted = input.sortedEarnedFirst(
            celebratedIDs: ["definitely.not.in.catalog"]
        )
        XCTAssertEqual(
            sorted.map(\.id),
            [.newcomer, .experimenter, .bigSpender, .drinkLover],
            "Unknown celebrated ids should be ignored — only the currently-unlocked newcomer leads."
        )
    }
}

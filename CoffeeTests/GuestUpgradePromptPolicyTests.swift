import XCTest
@testable import Coffee

final class GuestUpgradePromptPolicyTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func trigger(
        isAnonymous: Bool = true,
        records: Int,
        achievement: Bool = false,
        shown: Int = 0,
        lastAt: Date? = nil,
        at date: Date? = nil
    ) -> GuestUpgradePromptPolicy.Trigger? {
        GuestUpgradePromptPolicy.trigger(
            isAnonymous: isAnonymous,
            recordCount: records,
            hasUnlockedAchievement: achievement,
            history: .init(promptsShown: shown, lastPromptedAt: lastAt),
            now: date ?? now
        )
    }

    // MARK: - Who gets asked

    func test_neverPromptsANamedAccount() {
        XCTAssertNil(trigger(isAnonymous: false, records: 500, achievement: true))
    }

    func test_staysQuietBelowTheFirstThreshold() {
        XCTAssertNil(trigger(records: 9))
    }

    func test_firesAtTheFirstThreshold() {
        XCTAssertEqual(trigger(records: 10), .records(count: 10))
    }

    func test_firesOnALaterSaveIfTheThresholdSaveWasMissed() {
        // Nothing re-evaluates while the app is closed, so the count can
        // overshoot between two launches.
        XCTAssertEqual(trigger(records: 23), .records(count: 23))
    }

    // MARK: - Achievement trigger

    func test_firstAchievementBringsTheOpeningPromptForward() {
        XCTAssertEqual(trigger(records: 4, achievement: true), .firstAchievement)
    }

    func test_achievementOnTheVeryFirstCupsIsIgnored() {
        // "First coffee" unlocks on save number one; greeting a brand new
        // user with a signup sheet is the fastest way to lose them.
        XCTAssertNil(trigger(records: 1, achievement: true))
        XCTAssertNil(trigger(records: 2, achievement: true))
    }

    func test_achievementDoesNotJustifyTheSecondPrompt() {
        // Past the opening nudge, pacing is by record count alone.
        XCTAssertNil(
            trigger(records: 12, achievement: true, shown: 1)
        )
    }

    func test_secondPromptStillFiresOnItsOwnThreshold() {
        XCTAssertEqual(
            trigger(records: 40, achievement: true, shown: 1),
            .records(count: 40)
        )
    }

    // MARK: - Cooldown

    func test_cooldownSuppressesAnOtherwiseEligiblePrompt() {
        XCTAssertNil(
            trigger(
                records: 100,
                shown: 1,
                lastAt: now.addingTimeInterval(-6 * 24 * 60 * 60)
            )
        )
    }

    func test_promptResumesOnceTheCooldownElapses() {
        XCTAssertEqual(
            trigger(
                records: 100,
                shown: 1,
                lastAt: now.addingTimeInterval(-8 * 24 * 60 * 60)
            ),
            .records(count: 100)
        )
    }

    func test_cooldownBoundaryIsExclusive() {
        let lastAt = now.addingTimeInterval(-GuestUpgradePromptPolicy.cooldown)
        XCTAssertEqual(
            trigger(records: 100, shown: 1, lastAt: lastAt),
            .records(count: 100)
        )
    }

    // MARK: - Lifetime cap

    func test_thirdPromptIsTheLastOne() {
        XCTAssertEqual(
            trigger(records: 100, shown: 2, lastAt: nil),
            .records(count: 100)
        )
        XCTAssertNil(trigger(records: 5000, shown: 3, lastAt: nil))
    }

    func test_capHoldsEvenForAWildlyProlificGuest() {
        for shown in GuestUpgradePromptPolicy.maxPrompts...(
            GuestUpgradePromptPolicy.maxPrompts + 3
        ) {
            XCTAssertNil(
                trigger(records: 10_000, achievement: true, shown: shown),
                "shown=\(shown) should be past the cap"
            )
        }
    }

    // MARK: - Escalation walk-through

    func test_thresholdsWidenAcrossTheThreePrompts() {
        // Declining at ten cups is a signal; asking again at eleven would
        // not respect it.
        XCTAssertNil(trigger(records: 11, shown: 1))
        XCTAssertNil(trigger(records: 39, shown: 1))
        XCTAssertEqual(trigger(records: 40, shown: 1), .records(count: 40))

        XCTAssertNil(trigger(records: 99, shown: 2))
        XCTAssertEqual(trigger(records: 100, shown: 2), .records(count: 100))
    }

    func test_thresholdsAreOrderedAndMatchTheCap() {
        XCTAssertEqual(
            GuestUpgradePromptPolicy.recordThresholds,
            GuestUpgradePromptPolicy.recordThresholds.sorted()
        )
        XCTAssertEqual(
            GuestUpgradePromptPolicy.maxPrompts,
            GuestUpgradePromptPolicy.recordThresholds.count
        )
    }
}

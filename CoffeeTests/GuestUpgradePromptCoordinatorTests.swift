import XCTest
@testable import Coffee

@MainActor
final class GuestUpgradePromptCoordinatorTests: XCTestCase {

    /// The coordinator's clock is `@Sendable`, so the mutable "now" has to
    /// live outside the actor-isolated test case.
    private final class MutableClock: @unchecked Sendable {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
    }

    private let clock = MutableClock()

    private var clockNow: Date {
        get { clock.now }
        set { clock.now = newValue }
    }

    override func setUp() {
        super.setUp()
        clock.now = Date(timeIntervalSince1970: 1_700_000_000)
    }

    private func makeCoordinator(
        store: GuestUpgradePromptStore = InMemoryGuestUpgradePromptStore()
    ) -> GuestUpgradePromptCoordinator {
        GuestUpgradePromptCoordinator(
            userIDProvider: { "anon_1" },
            store: store,
            clock: { [clock] in clock.now }
        )
    }

    func test_evaluateRaisesAPromptAtTheThreshold() {
        let coordinator = makeCoordinator()
        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 10,
            hasUnlockedAchievement: false
        )
        XCTAssertEqual(coordinator.pending, .records(count: 10))
    }

    func test_evaluateStaysQuietForANamedAccount() {
        let coordinator = makeCoordinator()
        coordinator.evaluate(
            isAnonymous: false,
            recordCount: 10,
            hasUnlockedAchievement: true
        )
        XCTAssertNil(coordinator.pending)
    }

    func test_linkingClearsAPromptThatWasStillWaiting() {
        // Otherwise the sheet pops up as a reward for having just signed up
        // through the account screen.
        let coordinator = makeCoordinator()
        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 10,
            hasUnlockedAchievement: false
        )
        XCTAssertNotNil(coordinator.pending)

        coordinator.evaluate(
            isAnonymous: false,
            recordCount: 11,
            hasUnlockedAchievement: false
        )
        XCTAssertNil(coordinator.pending)
    }

    func test_aPendingPromptIsNotReplacedByALaterSave() {
        let coordinator = makeCoordinator()
        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 10,
            hasUnlockedAchievement: false
        )
        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 11,
            hasUnlockedAchievement: false
        )
        XCTAssertEqual(coordinator.pending, .records(count: 10))
    }

    func test_nothingIsCountedUntilTheSheetIsActuallyShown() {
        // A prompt can sit pending behind a celebration and then be
        // cancelled; charging one of the three for it would be a silent
        // loss.
        let store = InMemoryGuestUpgradePromptStore()
        let coordinator = makeCoordinator(store: store)
        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 10,
            hasUnlockedAchievement: false
        )
        XCTAssertEqual(store.loadHistory(for: "anon_1").promptsShown, 0)

        coordinator.markShown()
        XCTAssertEqual(store.loadHistory(for: "anon_1").promptsShown, 1)
        XCTAssertEqual(store.loadHistory(for: "anon_1").lastPromptedAt, clockNow)
    }

    func test_markShownIsANoOpWithoutAPendingPrompt() {
        let store = InMemoryGuestUpgradePromptStore()
        let coordinator = makeCoordinator(store: store)
        coordinator.markShown()
        XCTAssertEqual(store.loadHistory(for: "anon_1").promptsShown, 0)
    }

    func test_dismissedPromptDoesNotComeStraightBack() {
        let store = InMemoryGuestUpgradePromptStore()
        let coordinator = makeCoordinator(store: store)
        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 10,
            hasUnlockedAchievement: false
        )
        coordinator.markShown()
        coordinator.dismiss()

        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 11,
            hasUnlockedAchievement: false
        )
        XCTAssertNil(coordinator.pending)
    }

    func test_theSecondPromptArrivesAfterTheCooldownAndTheNextThreshold() {
        let store = InMemoryGuestUpgradePromptStore()
        let coordinator = makeCoordinator(store: store)
        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 10,
            hasUnlockedAchievement: false
        )
        coordinator.markShown()
        coordinator.dismiss()

        clockNow = clockNow.addingTimeInterval(30 * 24 * 60 * 60)
        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 40,
            hasUnlockedAchievement: false
        )
        XCTAssertEqual(coordinator.pending, .records(count: 40))
    }

    func test_theGuestIsNeverAskedAFourthTime() {
        let store = InMemoryGuestUpgradePromptStore()
        let coordinator = makeCoordinator(store: store)

        for count in [10, 40, 100] {
            coordinator.evaluate(
                isAnonymous: true,
                recordCount: count,
                hasUnlockedAchievement: true
            )
            XCTAssertNotNil(coordinator.pending, "expected a prompt at \(count)")
            coordinator.markShown()
            coordinator.dismiss()
            clockNow = clockNow.addingTimeInterval(30 * 24 * 60 * 60)
        }

        coordinator.evaluate(
            isAnonymous: true,
            recordCount: 400,
            hasUnlockedAchievement: true
        )
        XCTAssertNil(coordinator.pending)
    }
}

final class GuestUpgradePromptStoreTests: XCTestCase {

    private func makeDefaults() throws -> UserDefaults {
        let name = "GuestUpgradePromptStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func test_freshInstallHasNoHistory() throws {
        let store = UserDefaultsGuestUpgradePromptStore(defaults: try makeDefaults())
        let history = store.loadHistory(for: "u1")
        XCTAssertEqual(history.promptsShown, 0)
        // Not `Date(timeIntervalSince1970: 0)` — a missing timestamp has to
        // read as "never asked", not as "asked in 1970", or the cooldown
        // would silently pass on a fresh install.
        XCTAssertNil(history.lastPromptedAt)
    }

    func test_markPromptedAccumulates() throws {
        let store = UserDefaultsGuestUpgradePromptStore(defaults: try makeDefaults())
        let first = Date(timeIntervalSince1970: 1_700_000_000)
        let second = first.addingTimeInterval(1_000)

        store.markPrompted(at: first, for: "u1")
        store.markPrompted(at: second, for: "u1")

        let history = store.loadHistory(for: "u1")
        XCTAssertEqual(history.promptsShown, 2)
        XCTAssertEqual(
            history.lastPromptedAt?.timeIntervalSince1970,
            second.timeIntervalSince1970
        )
    }

    func test_historyIsKeyedPerUser() throws {
        let store = UserDefaultsGuestUpgradePromptStore(defaults: try makeDefaults())
        store.markPrompted(at: .now, for: "u1")
        XCTAssertEqual(store.loadHistory(for: "u2").promptsShown, 0)
    }
}

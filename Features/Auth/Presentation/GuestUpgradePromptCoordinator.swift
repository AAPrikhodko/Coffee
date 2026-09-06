import Foundation
import Observation

/// Holds the pending guest-upgrade prompt, if any.
///
/// Shaped after `SaveCelebrationCoordinator`: the shell owns one per
/// authenticated session, feeds it events, and reads a single observable
/// property to decide what to put on screen. The decision itself lives in
/// the pure `GuestUpgradePromptPolicy`; this type only supplies the inputs,
/// records the outcome, and holds the result.
///
/// Deliberately *not* responsible for sequencing against celebrations. The
/// shell presents the sheet only while no toast, milestone or achievement
/// overlay is visible, so a prompt that becomes pending mid-celebration
/// simply waits for the screen to clear. Encoding that here would duplicate
/// state the shell already has.
@MainActor
@Observable
public final class GuestUpgradePromptCoordinator {

    /// Non-nil when a prompt is owed. Cleared by `dismiss()` or when the
    /// user stops being a guest.
    public private(set) var pending: GuestUpgradePromptPolicy.Trigger?

    private let userIDProvider: @MainActor () -> String
    private let store: GuestUpgradePromptStore
    private let clock: @Sendable () -> Date

    public init(
        userIDProvider: @escaping @MainActor () -> String,
        store: GuestUpgradePromptStore,
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.userIDProvider = userIDProvider
        self.store = store
        self.clock = clock
    }

    /// Re-evaluates whether a prompt is owed.
    ///
    /// Called after each save. Cheap enough to call more often — it is two
    /// `UserDefaults` reads and a comparison — but a save is the only event
    /// that can move `recordCount`, and the achievement flag only ever
    /// changes on the back of one.
    public func evaluate(
        isAnonymous: Bool,
        recordCount: Int,
        hasUnlockedAchievement: Bool
    ) {
        guard isAnonymous else {
            // A linked account has nothing to upgrade, and a prompt left
            // pending from before the link would pop up as a reward for
            // signing up.
            pending = nil
            return
        }
        guard pending == nil else { return }

        let userID = userIDProvider()
        pending = GuestUpgradePromptPolicy.trigger(
            isAnonymous: isAnonymous,
            recordCount: recordCount,
            hasUnlockedAchievement: hasUnlockedAchievement,
            history: store.loadHistory(for: userID),
            now: clock()
        )
    }

    /// Marks the pending prompt as shown.
    ///
    /// Separate from `evaluate` because the shell defers presentation while
    /// a celebration is on screen: counting a prompt the moment it became
    /// eligible would burn one of the three on a sheet the user never saw.
    public func markShown() {
        guard pending != nil else { return }
        store.markPrompted(at: clock(), for: userIDProvider())
    }

    public func dismiss() {
        pending = nil
    }
}

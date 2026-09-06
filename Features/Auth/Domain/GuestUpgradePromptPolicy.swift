import Foundation

/// Decides whether a guest should be nudged to save their records, and
/// what to say when nudging them.
///
/// The tension here is the one C98 already settled for celebrations: the
/// prompt has to arrive often enough that people who would benefit see it,
/// and rarely enough that it never reads as nagging. An upgrade prompt is
/// worse than a celebration if overdone — a celebration you ignore is
/// confetti, a signup prompt you ignore is an ad.
///
/// So the rules are deliberately stingy. Three prompts across the entire
/// lifetime of a guest session, spaced by both a record count and a
/// cooldown, and then silence forever. The permanent entry point in
/// Settings → Account (C102a) is what carries the feature after that; this
/// is only here to make sure people find it before they lose something.
public enum GuestUpgradePromptPolicy {

    /// Why the prompt is firing. Drives the sheet's headline so the moment
    /// is acknowledged instead of the same generic pitch three times.
    public enum Trigger: Equatable, Sendable {
        /// Reached one of the record thresholds. Carries the count so the
        /// copy can name it.
        case records(count: Int)
        /// Unlocked the first achievement. A better moment than a round
        /// number, because the user is already feeling good about the app.
        case firstAchievement
    }

    /// Everything persisted about past prompting, in one value so the
    /// policy stays a pure function of its inputs.
    public struct History: Equatable, Sendable {
        public let promptsShown: Int
        public let lastPromptedAt: Date?

        public init(promptsShown: Int = 0, lastPromptedAt: Date? = nil) {
            self.promptsShown = promptsShown
            self.lastPromptedAt = lastPromptedAt
        }
    }

    // MARK: - Tuning

    /// Record counts at which the first, second and third prompt become
    /// eligible. Widening gaps: someone who declined at ten cups has said
    /// something, and asking again at eleven would not respect it.
    public static let recordThresholds = [10, 40, 100]

    /// Hard lifetime cap. After this many, the guest is never asked again.
    public static var maxPrompts: Int { recordThresholds.count }

    /// Minimum gap between two prompts, regardless of thresholds.
    public static let cooldown: TimeInterval = 7 * 24 * 60 * 60

    /// The first achievement can bring the opening prompt forward, but not
    /// to the very first cup — the "first coffee" achievement fires on save
    /// number one, and greeting a brand-new user with a signup sheet is the
    /// fastest way to lose them.
    public static let minimumRecordsForAchievementTrigger = 3

    // MARK: - Decision

    /// - Parameters:
    ///   - isAnonymous: Only guests are ever prompted. A linked account has
    ///     nothing to upgrade.
    ///   - recordCount: Records the user has saved.
    ///   - hasUnlockedAchievement: Whether any achievement is unlocked.
    ///   - history: What we have already shown, and when.
    ///   - now: Wall clock, injected so the cooldown is testable.
    /// - Returns: The trigger to present, or `nil` to stay quiet.
    public static func trigger(
        isAnonymous: Bool,
        recordCount: Int,
        hasUnlockedAchievement: Bool,
        history: History,
        now: Date
    ) -> Trigger? {
        guard isAnonymous else { return nil }
        guard history.promptsShown < maxPrompts else { return nil }

        if let last = history.lastPromptedAt,
           now.timeIntervalSince(last) < cooldown {
            return nil
        }

        // An achievement only ever justifies the *opening* prompt. Later
        // ones are paced by record count alone, because by then the user
        // has seen the pitch and unlocking another badge is not new
        // information about how much they stand to lose.
        if history.promptsShown == 0,
           hasUnlockedAchievement,
           recordCount >= minimumRecordsForAchievementTrigger {
            return .firstAchievement
        }

        guard recordCount >= recordThresholds[history.promptsShown] else {
            return nil
        }
        return .records(count: recordCount)
    }
}

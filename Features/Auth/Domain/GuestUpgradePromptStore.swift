import Foundation

/// Persistence boundary for "how many times have we already asked this
/// guest to save their records, and when was the last time?"
///
/// Per-user keyed like `SaveMilestoneStore` and `UnlockEventStore`, and
/// backed by `UserDefaults` for the same reason: it is device-local
/// bookkeeping about what this install has shown, not user data. Writing it
/// to Firestore would be worse than useless here — a guest by definition has
/// no account to sync it to.
public protocol GuestUpgradePromptStore: Sendable {

    func loadHistory(for userID: String) -> GuestUpgradePromptPolicy.History

    /// Records that a prompt was shown at `date`, bumping the counter.
    func markPrompted(at date: Date, for userID: String)
}

// MARK: - UserDefaults-backed implementation

public final class UserDefaultsGuestUpgradePromptStore:
    GuestUpgradePromptStore, @unchecked Sendable {

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadHistory(for userID: String) -> GuestUpgradePromptPolicy.History {
        let shown = defaults.integer(forKey: Self.countKey(for: userID))
        // `double(forKey:)` returns 0 for a missing key, which is a real
        // date (1970) rather than "never asked". The count is the honest
        // signal for that, so we only trust the timestamp once it exists.
        let raw = defaults.object(forKey: Self.dateKey(for: userID)) as? Double
        return GuestUpgradePromptPolicy.History(
            promptsShown: shown,
            lastPromptedAt: raw.map(Date.init(timeIntervalSince1970:))
        )
    }

    public func markPrompted(at date: Date, for userID: String) {
        let current = defaults.integer(forKey: Self.countKey(for: userID))
        defaults.set(current &+ 1, forKey: Self.countKey(for: userID))
        defaults.set(date.timeIntervalSince1970, forKey: Self.dateKey(for: userID))
    }

    static func countKey(for userID: String) -> String {
        "auth.guestUpgradePrompt.\(suffix(for: userID)).count"
    }

    static func dateKey(for userID: String) -> String {
        "auth.guestUpgradePrompt.\(suffix(for: userID)).lastAt"
    }

    private static func suffix(for userID: String) -> String {
        userID.isEmpty ? "_anonymous" : userID
    }
}

// MARK: - In-memory implementation (tests + previews)

public final class InMemoryGuestUpgradePromptStore:
    GuestUpgradePromptStore, @unchecked Sendable {

    private var storage: [String: GuestUpgradePromptPolicy.History]
    private let queue = DispatchQueue(label: "InMemoryGuestUpgradePromptStore")

    public init(seed: [String: GuestUpgradePromptPolicy.History] = [:]) {
        self.storage = seed
    }

    public func loadHistory(for userID: String) -> GuestUpgradePromptPolicy.History {
        queue.sync { storage[userID] ?? GuestUpgradePromptPolicy.History() }
    }

    public func markPrompted(at date: Date, for userID: String) {
        queue.sync {
            let current = storage[userID] ?? GuestUpgradePromptPolicy.History()
            storage[userID] = GuestUpgradePromptPolicy.History(
                promptsShown: current.promptsShown + 1,
                lastPromptedAt: date
            )
        }
    }
}

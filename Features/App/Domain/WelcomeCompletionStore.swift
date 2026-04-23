import Foundation

/// Persistence contract for the "user has already seen the onboarding
/// welcome pager" flag.
///
/// Factored into a protocol so tests and previews can substitute an
/// in-memory store without touching `UserDefaults.standard`, which is
/// process-wide and would bleed state between test cases.
public protocol WelcomeCompletionStore: Sendable {
    var hasCompletedWelcome: Bool { get }
    func markCompleted()
    func reset()
}

// MARK: - UserDefaults implementation

/// Production implementation — writes a single `Bool` into UserDefaults.
///
/// We intentionally do *not* use NSUbiquitousKeyValueStore here: whether
/// the welcome screen was seen is a per-device UX consideration, not a
/// product-level preference worth syncing across devices.
public final class UserDefaultsWelcomeCompletionStore: WelcomeCompletionStore, @unchecked Sendable {

    private static let key = "welcome.hasCompleted"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var hasCompletedWelcome: Bool {
        defaults.bool(forKey: Self.key)
    }

    public func markCompleted() {
        defaults.set(true, forKey: Self.key)
    }

    public func reset() {
        defaults.removeObject(forKey: Self.key)
    }
}

// MARK: - In-memory implementation

/// Preview / unit-test store. Thread-safe via a lock so router tests that
/// hop actors do not race on the flag.
public final class InMemoryWelcomeCompletionStore: WelcomeCompletionStore, @unchecked Sendable {

    private let lock = NSLock()
    private var value: Bool

    public init(hasCompletedWelcome: Bool = false) {
        self.value = hasCompletedWelcome
    }

    public var hasCompletedWelcome: Bool {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    public func markCompleted() {
        lock.lock(); defer { lock.unlock() }
        value = true
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        value = false
    }
}

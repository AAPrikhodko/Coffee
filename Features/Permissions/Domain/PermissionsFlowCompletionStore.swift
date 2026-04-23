import Foundation

/// Persists the "user has stepped through the permissions wizard" flag.
///
/// Mirrors the pattern of `WelcomeCompletionStore`: a tiny protocol with
/// a `UserDefaults` implementation for production and an in-memory
/// implementation for tests, previews, and the debug menu. Completion is
/// a one-way flag — once set, the router skips the wizard on subsequent
/// launches. Settings will expose a "Re-run permissions" entry later.
public protocol PermissionsFlowCompletionStore: Sendable {
    var hasCompletedPermissionsFlow: Bool { get }
    func markPermissionsFlowCompleted()
    func resetForDebug()
}

public final class UserDefaultsPermissionsFlowCompletionStore: PermissionsFlowCompletionStore, @unchecked Sendable {

    private static let key = "permissionsFlow.completed.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var hasCompletedPermissionsFlow: Bool {
        defaults.bool(forKey: Self.key)
    }

    public func markPermissionsFlowCompleted() {
        defaults.set(true, forKey: Self.key)
    }

    public func resetForDebug() {
        defaults.removeObject(forKey: Self.key)
    }
}

public final class InMemoryPermissionsFlowCompletionStore: PermissionsFlowCompletionStore, @unchecked Sendable {

    private let lock = NSLock()
    private var value: Bool

    public init(initialValue: Bool = false) {
        self.value = initialValue
    }

    public var hasCompletedPermissionsFlow: Bool {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    public func markPermissionsFlowCompleted() {
        lock.lock(); defer { lock.unlock() }
        value = true
    }

    public func resetForDebug() {
        lock.lock(); defer { lock.unlock() }
        value = false
    }
}

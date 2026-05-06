import Foundation

/// Test-/preview-friendly implementation of `ChartsPreferences`.
///
/// State lives entirely in memory, guarded by a lock so concurrent
/// reads/writes from background tasks don't trip Sendable. Useful
/// in three places:
///
/// - Unit tests for `ChartsViewModel` — feed in a seeded state
///   to verify the VM picks it up on `start()`.
/// - SwiftUI previews — instantiate without touching the real
///   `UserDefaults` shared with the rest of the app.
/// - Snapshot tests / fixtures — round-trip through `save(_:)`
///   without polluting the simulator's defaults database.
public final class InMemoryChartsPreferences: ChartsPreferences, @unchecked Sendable {

    private let lock = NSLock()
    private var state: ChartsPreferenceState

    public init(initial: ChartsPreferenceState = .empty) {
        self.state = initial
    }

    public func loadAll() -> ChartsPreferenceState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    public func save(_ state: ChartsPreferenceState) {
        lock.lock()
        defer { lock.unlock() }
        self.state = state
    }
}

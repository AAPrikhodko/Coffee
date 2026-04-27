import Foundation

/// In-memory implementation of `UserDrinkSizeRepository` used by
/// previews, ViewModel tests, and SwiftUI snapshot tests.
///
/// Modelled on `InMemoryUserDrinkTypeRepository` so the two behave
/// identically from the outside: every mutation re-emits the full
/// collection on each registered observer, and the lock-guarded
/// storage lets concurrent tasks call into the mock without
/// `Sendable` warnings.
public final class InMemoryUserDrinkSizeRepository: UserDrinkSizeRepository, @unchecked Sendable {

    private let lock = NSLock()
    /// Storage is keyed by `userID` so a single repository instance
    /// can be reused across sign-in / account-switch in tests.
    private var storage: [String: [UUID: UserDrinkSize]] = [:]
    /// Observers indexed by `(userID, observerToken)` so a sign-out
    /// closes the corresponding stream cleanly even if the consumer
    /// forgot to cancel.
    private struct ObserverKey: Hashable {
        let userID: String
        let token: UUID
    }
    private var observers: [ObserverKey: AsyncStream<[UserDrinkSize]>.Continuation] = [:]

    public init(seed: [String: [UserDrinkSize]] = [:]) {
        for (userID, sizes) in seed {
            var bucket: [UUID: UserDrinkSize] = [:]
            for size in sizes { bucket[size.id] = size }
            storage[userID] = bucket
        }
    }

    // MARK: - UserDrinkSizeRepository

    public func observe(userID: String) -> AsyncStream<[UserDrinkSize]> {
        AsyncStream { continuation in
            let key = ObserverKey(userID: userID, token: UUID())
            let initial = withLock { () -> [UserDrinkSize] in
                observers[key] = continuation
                return Array((storage[userID] ?? [:]).values)
            }
            continuation.yield(initial)

            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.withLock {
                    self.observers.removeValue(forKey: key)
                }
            }
        }
    }

    public func add(_ size: UserDrinkSize, userID: String) async throws {
        mutate(userID: userID) { bucket in
            bucket[size.id] = size
        }
    }

    public func delete(id: UUID, userID: String) async throws {
        mutate(userID: userID) { bucket in
            bucket.removeValue(forKey: id)
        }
    }

    // MARK: - Private

    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    private func mutate(
        userID: String,
        _ body: (inout [UUID: UserDrinkSize]) -> Void
    ) {
        let (snapshot, observerSnapshot): ([UserDrinkSize], [AsyncStream<[UserDrinkSize]>.Continuation]) = withLock {
            var bucket = storage[userID] ?? [:]
            body(&bucket)
            storage[userID] = bucket
            let observerStreams = observers
                .filter { $0.key.userID == userID }
                .map(\.value)
            return (Array(bucket.values), observerStreams)
        }
        for observer in observerSnapshot {
            observer.yield(snapshot)
        }
    }
}

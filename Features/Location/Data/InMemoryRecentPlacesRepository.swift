import Foundation

extension Location {
    /// In-memory `RecentPlacesRepository` for SwiftUI previews and
    /// unit tests.
    ///
    /// Mirrors the Firestore implementation's contract:
    /// - Snapshot listener semantics — every `observe(userID:)` call
    ///   gets the current list immediately, then again on every
    ///   `upsert` / `delete`.
    /// - Trim policy: keeps the newest `Location.recentPlacesCap`
    ///   entries; older ones are silently dropped on every upsert.
    /// - Dedup: an `upsert` of an already-present place updates its
    ///   `lastUsedAt` rather than appending a duplicate.
    public final class InMemoryRecentPlacesRepository: RecentPlacesRepository, @unchecked Sendable {

        private let lock = NSLock()
        private var perUser: [String: [RecentPlace]] = [:]
        private var continuations: [String: [UUID: AsyncStream<[RecentPlace]>.Continuation]] = [:]

        public init(seed: [String: [RecentPlace]] = [:]) {
            self.perUser = seed
        }

        // MARK: - Observe

        public func observe(userID: String) -> AsyncStream<[RecentPlace]> {
            AsyncStream<[RecentPlace]> { continuation in
                let token = UUID()
                lock.lock()
                let snapshot = perUser[userID] ?? []
                continuations[userID, default: [:]][token] = continuation
                lock.unlock()
                continuation.yield(snapshot)
                continuation.onTermination = { [weak self] _ in
                    guard let self else { return }
                    self.lock.lock()
                    self.continuations[userID]?.removeValue(forKey: token)
                    self.lock.unlock()
                }
            }
        }

        // MARK: - Upsert

        public func upsert(_ place: Place, userID: String, now: Date) async throws {
            let recent = RecentPlace(place: place, lastUsedAt: now)
            let snapshot: [RecentPlace] = locked {
                var list = perUser[userID] ?? []
                list.removeAll { $0.id == recent.id }
                list.append(recent)
                list.sort { $0.lastUsedAt > $1.lastUsedAt }
                if list.count > Location.recentPlacesCap {
                    list = Array(list.prefix(Location.recentPlacesCap))
                }
                perUser[userID] = list
                return list
            }
            broadcast(snapshot, for: userID)
        }

        // MARK: - Delete

        public func delete(id: UUID, userID: String) async throws {
            let snapshot: [RecentPlace] = locked {
                var list = perUser[userID] ?? []
                list.removeAll { $0.id == id }
                perUser[userID] = list
                return list
            }
            broadcast(snapshot, for: userID)
        }

        // MARK: - Helpers

        private func locked<T>(_ body: () -> T) -> T {
            lock.lock(); defer { lock.unlock() }
            return body()
        }

        private func broadcast(_ snapshot: [RecentPlace], for userID: String) {
            let conts: [AsyncStream<[RecentPlace]>.Continuation] = locked {
                Array(continuations[userID]?.values ?? [:].values)
            }
            for cont in conts {
                cont.yield(snapshot)
            }
        }
    }
}

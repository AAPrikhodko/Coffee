import Foundation

/// In-memory `RecordRepository` used by previews, ViewModel unit
/// tests, and SwiftUI snapshot tests.
///
/// Behaviour mirrors the Firestore implementation closely enough that
/// ViewModel tests written against this mock keep working when the
/// real backend is swapped in:
///
/// - Mutations advance `updatedAt` to a controlled clock so tests can
///   assert ordering deterministically.
/// - `observeAll()` emits the current state immediately, then again
///   after every mutation — exactly like Firestore's snapshot
///   listener.
/// - `fetchPage` paginates newest-first by `date`, mirroring the
///   index used in production.
///
/// All shared state is guarded by an `NSLock` so the mock can be used
/// concurrently from `Task` groups in tests without `Sendable`
/// warnings flagging it.
public final class RecordRepositoryMock: RecordRepository, @unchecked Sendable {

    /// Closure-based clock so tests can advance time deterministically.
    /// Defaults to `Date.init` for production-like behaviour.
    private let clock: @Sendable () -> Date

    private let lock = NSLock()
    private var storage: [UUID: Record] = [:]
    /// Live continuations registered via `observeAll()`. We keep the
    /// list weak-by-id (UUID) so callers can deregister by cancelling
    /// the underlying `Task`.
    private var observers: [UUID: AsyncStream<[Record]>.Continuation] = [:]

    public init(
        seed: [Record] = [],
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.clock = clock
        for record in seed {
            self.storage[record.id] = record
        }
    }

    // MARK: - Mutations

    public func create(_ record: Record) async throws -> Record {
        let now = clock()
        let stamped = Record(
            id: record.id,
            userID: record.userID,
            drinkTypeID: record.drinkTypeID,
            drinkSizeID: record.drinkSizeID,
            price: record.price,
            date: record.date,
            place: record.place,
            rating: record.rating,
            notes: record.notes,
            createdAt: now,
            updatedAt: now,
            photoURLs: record.photoURLs,
            sharesToFeed: record.sharesToFeed
        )
        return mutate { storage in
            storage[stamped.id] = stamped
            return stamped
        }
    }

    public func update(_ record: Record) async throws -> Record {
        let now = clock()
        return try mutateThrowing { storage in
            guard let existing = storage[record.id] else {
                throw RecordRepositoryError.notFound
            }
            let stamped = Record(
                id: record.id,
                userID: record.userID,
                drinkTypeID: record.drinkTypeID,
                drinkSizeID: record.drinkSizeID,
                price: record.price,
                date: record.date,
                place: record.place,
                rating: record.rating,
                notes: record.notes,
                createdAt: existing.createdAt,
                updatedAt: now,
                photoURLs: record.photoURLs,
                sharesToFeed: record.sharesToFeed
            )
            storage[stamped.id] = stamped
            return stamped
        }
    }

    public func delete(id: UUID) async throws {
        _ = mutate { storage in
            storage.removeValue(forKey: id)
        }
    }

    // MARK: - Reads

    public func fetch(id: UUID) async throws -> Record {
        try withLock {
            guard let record = storage[id] else { throw RecordRepositoryError.notFound }
            return record
        }
    }

    public func fetchPage(limit: Int, cursor: String?) async throws -> RecordPage {
        precondition(limit > 0, "fetchPage(limit:) requires a positive limit")

        let snapshot = withLock { Array(storage.values) }

        let sorted = snapshot.sorted { lhs, rhs in
            // Stable secondary sort on id so two records with the same
            // date never swap order between calls — important for the
            // cursor to remain valid across paginated reads.
            if lhs.date == rhs.date { return lhs.id.uuidString > rhs.id.uuidString }
            return lhs.date > rhs.date
        }

        let startIndex: Int
        if let cursor, let parsed = UUID(uuidString: cursor),
           let position = sorted.firstIndex(where: { $0.id == parsed }) {
            startIndex = position + 1
        } else {
            startIndex = 0
        }

        let endIndex = min(startIndex + limit, sorted.count)
        guard startIndex < endIndex else {
            return RecordPage(records: [], cursor: nil)
        }
        let page = Array(sorted[startIndex..<endIndex])
        let nextCursor = endIndex < sorted.count ? page.last?.id.uuidString : nil
        return RecordPage(records: page, cursor: nextCursor)
    }

    public func observeAll() -> AsyncStream<[Record]> {
        AsyncStream { continuation in
            let token = UUID()
            let initial = withLock { () -> [Record] in
                observers[token] = continuation
                return Array(storage.values)
            }

            continuation.yield(initial)

            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.withLock {
                    self.observers.removeValue(forKey: token)
                }
            }
        }
    }

    // MARK: - Private helpers

    /// Synchronous critical section. Wrapping `lock.lock/unlock` in
    /// a non-async closure suppresses the Swift 6 "lock unavailable
    /// from async context" warning while keeping behaviour identical.
    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    private func mutate<T>(_ body: (inout [UUID: Record]) -> T) -> T {
        let (result, snapshot, observerSnapshot): (T, [Record], [AsyncStream<[Record]>.Continuation]) = withLock {
            let result = body(&storage)
            return (result, Array(storage.values), Array(observers.values))
        }
        for observer in observerSnapshot {
            observer.yield(snapshot)
        }
        return result
    }

    private func mutateThrowing<T>(_ body: (inout [UUID: Record]) throws -> T) throws -> T {
        let (result, snapshot, observerSnapshot): (T, [Record], [AsyncStream<[Record]>.Continuation]) =
            try withLock {
                let result = try body(&storage)
                return (result, Array(storage.values), Array(observers.values))
            }
        for observer in observerSnapshot {
            observer.yield(snapshot)
        }
        return result
    }
}

// MARK: - Fixtures

extension Record {
    /// Convenience builder for tests / previews. Defaults match the
    /// bundled catalogs so the resulting record can be used by both
    /// production code paths and `AppCatalogs.preview` lookups.
    public static func fixture(
        id: UUID = UUID(),
        userID: String = "preview-user",
        drinkTypeID: String = "americano",
        drinkSizeID: String = "ml250",
        price: Money = Money(amount: 4.50, currencyCode: "USD"),
        date: Date = Date(timeIntervalSince1970: 1_700_000_000),
        place: Location.Place = .fixture,
        rating: Int? = 5,
        notes: String? = nil,
        createdAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        photoURLs: [String] = []
    ) -> Record {
        Record(
            id: id,
            userID: userID,
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: price,
            date: date,
            place: place,
            rating: rating,
            notes: notes,
            createdAt: createdAt,
            updatedAt: updatedAt,
            photoURLs: photoURLs
        )
    }
}

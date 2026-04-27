import Foundation

/// In-memory `FXService` for previews and tests. Holds a
/// configurable map of `isoDate -> FXSnapshot` and serves both
/// `latestSnapshot()` and `fetchSnapshot(forISODate:)` from it.
///
/// `latest` resolves to whichever stored snapshot has the largest
/// `date`, mirroring the `order(by:date, descending:).limit(1)`
/// behaviour of the Firestore implementation.
///
/// Why thread-safe
/// ---------------
///
/// View models call into `FXService` from arbitrary actors. The
/// real Firestore SDK serializes its own state internally, so the
/// mock has to do the same to be a drop-in replacement. We use the
/// same `withLock` pattern as `RecordRepositoryMock` to keep the
/// async-context warning at bay.
public final class FXServiceMock: FXService, @unchecked Sendable {

    // MARK: - State

    private let lock = NSLock()
    private var storage: [String: FXSnapshot] = [:]

    /// When non-nil, every call throws this error instead of consulting
    /// `storage`. Tests use this to exercise repository error paths
    /// without having to remove documents.
    public var stubbedError: FXServiceError?

    // MARK: - Init

    /// - Parameter snapshots: Initial dataset. The keys are ISO-date
    ///   strings (`YYYY-MM-DD`). Tests typically pass `.fixture` for
    ///   a single sensible default snapshot.
    public init(snapshots: [String: FXSnapshot] = [:]) {
        self.storage = snapshots
    }

    // MARK: - Test helpers

    /// Replaces the entire snapshot dataset.
    public func setSnapshots(_ snapshots: [String: FXSnapshot]) {
        withLock { storage = snapshots }
    }

    /// Inserts/updates a single snapshot keyed by its ISO date.
    public func upsert(_ snapshot: FXSnapshot, forISODate isoDate: String) {
        withLock { storage[isoDate] = snapshot }
    }

    // MARK: - FXService

    public func latestSnapshot() async throws -> FXSnapshot {
        if let stubbedError { throw stubbedError }
        let snapshot = withLock {
            storage.values.max(by: { $0.date < $1.date })
        }
        guard let snapshot else { throw FXServiceError.notFound }
        return snapshot
    }

    public func fetchSnapshot(forISODate isoDate: String) async throws -> FXSnapshot {
        if let stubbedError { throw stubbedError }
        let snapshot = withLock { storage[isoDate] }
        guard let snapshot else { throw FXServiceError.notFound }
        return snapshot
    }

    // MARK: - Locking

    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

// MARK: - Fixtures

#if DEBUG
extension FXSnapshot {
    /// Convenience fixture for previews and tests. Rates are taken
    /// from a real ECB-via-Frankfurter sample; tests that care about
    /// specific values should construct their own snapshot rather
    /// than relying on these.
    public static func fixture(
        isoDate: String = "2026-04-26",
        base: String = "EUR",
        rates: [String: Decimal] = [
            "USD": Decimal(string: "1.0825")!,
            "GBP": Decimal(string: "0.8612")!,
            "JPY": Decimal(string: "168.45")!,
            "CHF": Decimal(string: "0.9785")!,
            "RUB": Decimal(string: "98.42")!,
            "TRY": Decimal(string: "35.18")!,
        ]
    ) -> FXSnapshot {
        FXSnapshot(
            date: FXSnapshotMapper.parseISODate(isoDate) ?? Date(),
            base: base,
            fetchedAt: Date(),
            source: "frankfurter.dev",
            rates: rates
        )
    }
}
#endif

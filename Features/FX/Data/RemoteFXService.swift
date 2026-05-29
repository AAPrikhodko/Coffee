import Foundation
import os

/// `FXService` implementation that fetches rates directly from
/// `@fawazahmed0/currency-api` (via `CurrencyAPIClient`) with a
/// `UserDefaults`-backed cache. Replaces `FirestoreFXService` as
/// the production wiring in C89.5.
///
/// Why this lives in `Data/`
/// -------------------------
///
/// `FXService` is a Domain protocol. `RemoteFXService` is one
/// concrete implementation; `FirestoreFXService` is another (kept
/// in the codebase but no longer wired — see C89.5 entry in
/// `docs/phase-status.md` for the trade-off discussion). View
/// models depend only on the protocol so the swap is invisible
/// outside `ServiceContainer`.
///
/// Cache contract
/// --------------
///
///   - **Fresh hit** (cache age < `ttl`): return cached snapshot,
///     no network round-trip. Default TTL is 24 hours, matching the
///     daily upstream publication cadence — fetching more often is
///     wasted bytes.
///   - **Stale-fallthrough**: if cache age exceeds TTL we try a fetch.
///     On success we write the new snapshot back. On *any* failure
///     (network, parse) we still return the stale cached snapshot —
///     better stale rates than no rates at all. View models surface
///     no error in this path; logs record the failure for diagnostics.
///   - **Cold path** (no cache yet): a fetch is required. On failure
///     we throw `FXServiceError.offline` — same surface as the old
///     Firestore-backed implementation, so error UI is unchanged.
///
/// `fetchSnapshot(forISODate:)` is a best-effort historic lookup:
/// since this implementation only tracks "today's" snapshot, it
/// returns the cached snapshot iff its `date` matches the requested
/// ISO date, else `.notFound`. No iOS caller currently uses the
/// historic API — kept around for protocol parity and possible
/// future use.
public final class RemoteFXService: FXService, @unchecked Sendable {

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Coffee",
        category: "RemoteFXService"
    )

    /// 24 hours. The upstream feed re-publishes once a day around
    /// 00:05 GMT; we don't need to be more aggressive than that.
    public static let defaultTTL: TimeInterval = 60 * 60 * 24

    /// Default base currency. Kept on EUR for continuity with the
    /// historic Firestore pipeline; `FXSnapshot.convert` is base-
    /// agnostic so any base would work mathematically.
    public static let defaultBase = "EUR"

    // MARK: - Dependencies

    private let client: CurrencyAPIClient
    private let cache: FXSnapshotCache
    private let ttl: TimeInterval
    private let base: String
    private let now: @Sendable () -> Date

    // MARK: - Init

    public init(
        client: CurrencyAPIClient = LiveCurrencyAPIClient(),
        cache: FXSnapshotCache = UserDefaultsFXSnapshotCache(),
        ttl: TimeInterval = RemoteFXService.defaultTTL,
        base: String = RemoteFXService.defaultBase,
        now: @Sendable @escaping () -> Date = Date.init
    ) {
        self.client = client
        self.cache = cache
        self.ttl = ttl
        self.base = base
        self.now = now
    }

    // MARK: - FXService

    public func latestSnapshot() async throws -> FXSnapshot {
        let cached = try? cache.read()

        // Fresh cache short-circuits the network entirely.
        if let cached, isFresh(cached) {
            return cached
        }

        // Cold path or stale cache → try a fetch.
        let fetched: FXSnapshot
        do {
            fetched = try await client.fetchLatest(base: base)
        } catch {
            // Fetch failed. If we have a stale cache, ride on it —
            // FX rates from yesterday are far better than no rates.
            if let cached {
                Self.log.notice("currency-api fetch failed, returning stale cache (age \(self.cached(age: cached), privacy: .public)s): \(String(describing: error), privacy: .public)")
                return cached
            }
            // No cache at all → propagate as offline. View models
            // already handle this case (Charts shows "no FX available").
            Self.log.error("currency-api fetch failed and no cache available: \(String(describing: error), privacy: .public)")
            throw Self.translate(error)
        }

        // Persist before returning so concurrent callers in the same
        // app session don't race on a parallel fetch.
        do {
            try cache.write(fetched)
        } catch {
            // Cache-write failures are non-fatal — log and continue.
            Self.log.error("FX cache write failed (non-fatal): \(String(describing: error), privacy: .public)")
        }
        return fetched
    }

    public func fetchSnapshot(forISODate isoDate: String) async throws -> FXSnapshot {
        // Best-effort: we only carry "today's" snapshot in cache, so
        // return it iff its date matches. Any other date → notFound.
        // No iOS caller exercises this path today; this exists for
        // protocol parity with FirestoreFXService.
        if let cached = try? cache.read(),
           FXSnapshotMapper.formatISODate(cached.date) == isoDate {
            return cached
        }
        throw FXServiceError.notFound
    }

    // MARK: - Helpers

    private func isFresh(_ snapshot: FXSnapshot) -> Bool {
        let age = now().timeIntervalSince(snapshot.fetchedAt)
        // Negative ages (clock skew / cache from "future") are treated
        // as fresh — better than fetching unnecessarily.
        return age < ttl
    }

    private func cached(age snapshot: FXSnapshot) -> Int {
        Int(now().timeIntervalSince(snapshot.fetchedAt))
    }

    private static func translate(_ error: Error) -> FXServiceError {
        if error is CurrencyAPIError {
            return .offline
        }
        return .underlying(error)
    }
}

// MARK: - Cache protocol

/// Persistence layer for the latest fetched `FXSnapshot`. Abstracted
/// behind a protocol so tests can swap in an in-memory implementation
/// without going through `UserDefaults` (which is process-global and
/// would leak state across tests in the same process).
public protocol FXSnapshotCache: Sendable {
    /// Returns the cached snapshot if any. Throws on read errors that
    /// indicate genuine corruption; missing-data is `nil` (not throw).
    func read() throws -> FXSnapshot?

    /// Replaces the cached snapshot with `snapshot`.
    func write(_ snapshot: FXSnapshot) throws

    /// Removes the cached snapshot, if any.
    func clear() throws
}

// MARK: - UserDefaults cache

/// Production cache backed by `UserDefaults.standard`. JSON-encoded
/// blob keyed at `"FX.cache.v1"`. Schema version is part of the key
/// so any future format change won't try to decode incompatible old
/// blobs — we just orphan the old key and fetch fresh.
public final class UserDefaultsFXSnapshotCache: FXSnapshotCache, @unchecked Sendable {

    /// Defaults key. The `.v1` suffix is intentional — bump if the
    /// `Envelope` schema below ever gains a non-backward-compatible
    /// change.
    public static let key = "FX.cache.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func read() throws -> FXSnapshot? {
        guard let data = defaults.data(forKey: Self.key) else {
            return nil
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        return try envelope.toSnapshot()
    }

    public func write(_ snapshot: FXSnapshot) throws {
        let envelope = Envelope(snapshot: snapshot)
        let data = try JSONEncoder().encode(envelope)
        defaults.set(data, forKey: Self.key)
    }

    public func clear() throws {
        defaults.removeObject(forKey: Self.key)
    }

    // MARK: - Envelope

    /// Encoded shape on disk. Rates are stored as `[String: String]`
    /// for the same reason the Firestore document does — `Decimal`
    /// round-tripped through Swift's default JSON-Decimal coding goes
    /// via Double, which loses precision. Strings preserve the source
    /// value byte-for-byte.
    private struct Envelope: Codable {
        let date: String       // ISO YYYY-MM-DD
        let base: String
        let fetchedAt: Date
        let source: String
        let rates: [String: String]

        init(snapshot: FXSnapshot) {
            self.date = FXSnapshotMapper.formatISODate(snapshot.date)
            self.base = snapshot.base
            self.fetchedAt = snapshot.fetchedAt
            self.source = snapshot.source
            var stringRates: [String: String] = [:]
            stringRates.reserveCapacity(snapshot.rates.count)
            for (code, decimal) in snapshot.rates {
                stringRates[code] = NSDecimalNumber(decimal: decimal)
                    .description(withLocale: Locale(identifier: "en_US_POSIX"))
            }
            self.rates = stringRates
        }

        func toSnapshot() throws -> FXSnapshot {
            guard let parsedDate = FXSnapshotMapper.parseISODate(date) else {
                throw CacheDecodeError.invalidDate(date)
            }
            var decimalRates: [String: Decimal] = [:]
            decimalRates.reserveCapacity(rates.count)
            for (code, value) in rates {
                guard let decimal = Decimal(
                    string: value,
                    locale: Locale(identifier: "en_US_POSIX")
                ) else {
                    throw CacheDecodeError.invalidDecimal(field: code, value: value)
                }
                decimalRates[code] = decimal
            }
            return FXSnapshot(
                date: parsedDate,
                base: base,
                fetchedAt: fetchedAt,
                source: source,
                rates: decimalRates
            )
        }
    }

    public enum CacheDecodeError: Error, Equatable {
        case invalidDate(String)
        case invalidDecimal(field: String, value: String)
    }
}

// MARK: - In-memory cache (tests)

#if DEBUG
/// Test double for `FXSnapshotCache`. Lives in a non-test target only
/// in DEBUG builds so unit tests in the main test target can use it
/// without extra plumbing.
public final class InMemoryFXSnapshotCache: FXSnapshotCache, @unchecked Sendable {

    private let lock = NSLock()
    private var stored: FXSnapshot?
    public private(set) var writeCount = 0
    public private(set) var readCount = 0

    public init(initial: FXSnapshot? = nil) {
        self.stored = initial
    }

    public func read() throws -> FXSnapshot? {
        lock.lock(); defer { lock.unlock() }
        readCount += 1
        return stored
    }

    public func write(_ snapshot: FXSnapshot) throws {
        lock.lock(); defer { lock.unlock() }
        stored = snapshot
        writeCount += 1
    }

    public func clear() throws {
        lock.lock(); defer { lock.unlock() }
        stored = nil
    }
}

/// Test double for `CurrencyAPIClient`. Returns a stubbed snapshot
/// (or throws a stubbed error) on each `fetchLatest` call. Tracks
/// the number of invocations for assertion in tests.
public final class CurrencyAPIClientMock: CurrencyAPIClient, @unchecked Sendable {

    public enum Stub: Sendable {
        case success(FXSnapshot)
        case failure(CurrencyAPIError)
    }

    private let lock = NSLock()
    private var queue: [Stub]
    private var defaultStub: Stub
    public private(set) var fetchCount = 0
    public private(set) var lastBase: String?

    /// - Parameter defaultStub: Used after the queue runs out.
    /// - Parameter queue: First-fetch-first-serve sequence of stubs.
    ///   Useful for tests that want different responses on consecutive
    ///   `fetchLatest` calls (e.g. fail-then-succeed retry).
    public init(default defaultStub: Stub, queue: [Stub] = []) {
        self.defaultStub = defaultStub
        self.queue = queue
    }

    public func fetchLatest(base: String) async throws -> FXSnapshot {
        lock.lock()
        fetchCount += 1
        lastBase = base
        let stub: Stub
        if queue.isEmpty {
            stub = defaultStub
        } else {
            stub = queue.removeFirst()
        }
        lock.unlock()

        switch stub {
        case .success(let snapshot): return snapshot
        case .failure(let error): throw error
        }
    }
}
#endif

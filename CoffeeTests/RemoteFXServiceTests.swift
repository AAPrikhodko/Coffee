import XCTest
@testable import Coffee

/// Tests for `RemoteFXService` — the orchestrator layer that combines
/// `CurrencyAPIClient` and `FXSnapshotCache` with TTL + stale-fallthrough
/// semantics. Network and storage are both stubbed so these tests run
/// in <50ms total without any external dependency.
final class RemoteFXServiceTests: XCTestCase {

    // MARK: - Fixtures

    private let baseDate = Date(timeIntervalSince1970: 1_748_534_400) // 2026-05-29 16:00 UTC

    private func makeSnapshot(
        ratesUSD usdRate: Decimal = 1.16,
        fetchedAt: Date? = nil,
        date isoDate: String = "2026-05-29"
    ) -> FXSnapshot {
        FXSnapshot(
            date: FXSnapshotMapper.parseISODate(isoDate)!,
            base: "EUR",
            fetchedAt: fetchedAt ?? baseDate,
            source: "currency-api",
            rates: [
                "USD": usdRate,
                "RUB": Decimal(string: "82.48")!,
                "GBP": Decimal(string: "0.86")!,
            ]
        )
    }

    private func makeService(
        client: CurrencyAPIClientMock,
        cache: InMemoryFXSnapshotCache,
        ttl: TimeInterval = RemoteFXService.defaultTTL,
        now: @Sendable @escaping () -> Date
    ) -> RemoteFXService {
        RemoteFXService(
            client: client,
            cache: cache,
            ttl: ttl,
            base: "EUR",
            now: now
        )
    }

    // MARK: - Fresh-cache short-circuit

    func test_latestSnapshot_returnsCachedWhenFresh() async throws {
        let cached = makeSnapshot(ratesUSD: Decimal(string: "1.10")!)
        let cache = InMemoryFXSnapshotCache(initial: cached)
        let client = CurrencyAPIClientMock(default: .success(makeSnapshot(ratesUSD: Decimal(string: "1.20")!)))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate.addingTimeInterval(60 * 60) } // 1h after cache fetched
        )

        let result = try await service.latestSnapshot()

        XCTAssertEqual(result, cached, "fresh cache should short-circuit network")
        XCTAssertEqual(client.fetchCount, 0, "no fetch when cache is fresh")
    }

    func test_latestSnapshot_treatsNegativeAgeAsFresh() async throws {
        // Cache claims it was fetched in the future (clock skew, restored
        // backup, or test fixture). Better to trust the data than to fetch.
        let cached = makeSnapshot(fetchedAt: baseDate.addingTimeInterval(60 * 60))
        let cache = InMemoryFXSnapshotCache(initial: cached)
        let client = CurrencyAPIClientMock(default: .success(makeSnapshot()))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate }
        )

        let result = try await service.latestSnapshot()

        XCTAssertEqual(result, cached)
        XCTAssertEqual(client.fetchCount, 0)
    }

    // MARK: - Stale-cache fetch

    func test_latestSnapshot_fetchesWhenCacheStale() async throws {
        let stale = makeSnapshot(ratesUSD: Decimal(string: "1.10")!)
        let fresh = makeSnapshot(ratesUSD: Decimal(string: "1.20")!,
                                  fetchedAt: baseDate.addingTimeInterval(48 * 3600))
        let cache = InMemoryFXSnapshotCache(initial: stale)
        let client = CurrencyAPIClientMock(default: .success(fresh))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate.addingTimeInterval(48 * 3600) } // 48h after stale
        )

        let result = try await service.latestSnapshot()

        XCTAssertEqual(result, fresh, "stale cache should be replaced by fresh fetch")
        XCTAssertEqual(client.fetchCount, 1)
        XCTAssertEqual(cache.writeCount, 1, "fresh fetch must be persisted")
    }

    func test_latestSnapshot_persistsFreshFetchToCache() async throws {
        let fresh = makeSnapshot()
        let cache = InMemoryFXSnapshotCache(initial: nil)
        let client = CurrencyAPIClientMock(default: .success(fresh))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate }
        )

        _ = try await service.latestSnapshot()

        let written = try cache.read()
        XCTAssertEqual(written, fresh)
    }

    // MARK: - Stale-fallthrough on fetch failure

    func test_latestSnapshot_returnsStaleWhenFetchFailsButCacheExists() async throws {
        let stale = makeSnapshot(ratesUSD: Decimal(string: "1.10")!)
        let cache = InMemoryFXSnapshotCache(initial: stale)
        let client = CurrencyAPIClientMock(default: .failure(.network("simulated outage")))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate.addingTimeInterval(48 * 3600) } // stale
        )

        let result = try await service.latestSnapshot()

        XCTAssertEqual(result, stale, "stale cache better than no rates at all")
        XCTAssertEqual(client.fetchCount, 1, "we DID try to refresh first")
        XCTAssertEqual(cache.writeCount, 0, "failure must not overwrite cache")
    }

    func test_latestSnapshot_returnsStaleEvenOnMalformedFetch() async throws {
        // Same fallthrough policy applies to malformed responses —
        // bad upstream data is no better than no data.
        let stale = makeSnapshot()
        let cache = InMemoryFXSnapshotCache(initial: stale)
        let client = CurrencyAPIClientMock(default: .failure(.malformed("date")))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate.addingTimeInterval(48 * 3600) }
        )

        let result = try await service.latestSnapshot()

        XCTAssertEqual(result, stale)
    }

    // MARK: - Cold path (no cache)

    func test_latestSnapshot_throwsOfflineWhenCacheEmptyAndFetchFails() async {
        let cache = InMemoryFXSnapshotCache(initial: nil)
        let client = CurrencyAPIClientMock(default: .failure(.network("first launch, no internet")))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate }
        )

        do {
            _ = try await service.latestSnapshot()
            XCTFail("expected .offline")
        } catch let error as FXServiceError {
            XCTAssertEqual(error, .offline, "cold-path failure must surface as offline")
        } catch {
            XCTFail("unexpected error type: \(error)")
        }
    }

    func test_latestSnapshot_fetchesAndPersistsOnFirstLaunch() async throws {
        let cache = InMemoryFXSnapshotCache(initial: nil)
        let snap = makeSnapshot()
        let client = CurrencyAPIClientMock(default: .success(snap))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate }
        )

        let result = try await service.latestSnapshot()

        XCTAssertEqual(result, snap)
        XCTAssertEqual(client.fetchCount, 1)
        XCTAssertEqual(cache.writeCount, 1)
    }

    // MARK: - TTL boundary

    func test_latestSnapshot_atExactTTLBoundaryIsTreatedAsStale() async throws {
        let cached = makeSnapshot()
        let cache = InMemoryFXSnapshotCache(initial: cached)
        let fresh = makeSnapshot(ratesUSD: Decimal(string: "1.30")!,
                                  fetchedAt: baseDate.addingTimeInterval(RemoteFXService.defaultTTL))
        let client = CurrencyAPIClientMock(default: .success(fresh))
        let service = makeService(
            client: client,
            cache: cache,
            now: { self.baseDate.addingTimeInterval(RemoteFXService.defaultTTL) }
        )

        _ = try await service.latestSnapshot()

        // age == TTL → !(age < TTL) → stale → fetch
        XCTAssertEqual(client.fetchCount, 1)
    }

    // MARK: - fetchSnapshot(forISODate:)

    func test_fetchSnapshot_returnsCachedSnapshotWhenDateMatches() async throws {
        let snap = makeSnapshot(date: "2026-05-29")
        let cache = InMemoryFXSnapshotCache(initial: snap)
        let client = CurrencyAPIClientMock(default: .failure(.network("should not be called")))
        let service = makeService(client: client, cache: cache, now: { self.baseDate })

        let result = try await service.fetchSnapshot(forISODate: "2026-05-29")

        XCTAssertEqual(result, snap)
        XCTAssertEqual(client.fetchCount, 0, "historic lookup should never hit network")
    }

    func test_fetchSnapshot_throwsNotFoundForOtherDates() async {
        let snap = makeSnapshot(date: "2026-05-29")
        let cache = InMemoryFXSnapshotCache(initial: snap)
        let client = CurrencyAPIClientMock(default: .failure(.network("should not be called")))
        let service = makeService(client: client, cache: cache, now: { self.baseDate })

        do {
            _ = try await service.fetchSnapshot(forISODate: "2026-05-28")
            XCTFail("expected .notFound for non-cached date")
        } catch let error as FXServiceError {
            XCTAssertEqual(error, .notFound)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func test_fetchSnapshot_throwsNotFoundWhenCacheEmpty() async {
        let cache = InMemoryFXSnapshotCache(initial: nil)
        let client = CurrencyAPIClientMock(default: .failure(.network("should not be called")))
        let service = makeService(client: client, cache: cache, now: { self.baseDate })

        do {
            _ = try await service.fetchSnapshot(forISODate: "2026-05-29")
            XCTFail("expected .notFound when cache empty")
        } catch let error as FXServiceError {
            XCTAssertEqual(error, .notFound)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    // MARK: - UserDefaultsFXSnapshotCache round-trip

    func test_userDefaultsCache_roundTripsAllFields() throws {
        // Use a non-standard suite so the test doesn't pollute the
        // app's real defaults / leak between test runs.
        let suiteName = "RemoteFXServiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let cache = UserDefaultsFXSnapshotCache(defaults: defaults)
        let original = makeSnapshot()

        try cache.write(original)
        let restored = try cache.read()

        XCTAssertEqual(restored, original)
    }

    func test_userDefaultsCache_returnsNilWhenEmpty() throws {
        let suiteName = "RemoteFXServiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let cache = UserDefaultsFXSnapshotCache(defaults: defaults)
        XCTAssertNil(try cache.read())
    }

    func test_userDefaultsCache_clearRemovesEntry() throws {
        let suiteName = "RemoteFXServiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let cache = UserDefaultsFXSnapshotCache(defaults: defaults)
        try cache.write(makeSnapshot())
        try cache.clear()

        XCTAssertNil(try cache.read())
    }

    func test_userDefaultsCache_preservesDecimalPrecisionThroughEncode() throws {
        // Regression: if we ever switch to plain Decimal-Codable the
        // round-trip would go through Double → precision loss for the
        // 8-decimal-place rates the upstream feed publishes.
        let suiteName = "RemoteFXServiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let cache = UserDefaultsFXSnapshotCache(defaults: defaults)
        let preciseRates: [String: Decimal] = [
            "USD": Decimal(string: "1.16390450")!,
            "RUB": Decimal(string: "82.47879100")!,
            "JPY": Decimal(string: "185.47757646")!,
        ]
        let original = FXSnapshot(
            date: FXSnapshotMapper.parseISODate("2026-05-29")!,
            base: "EUR",
            fetchedAt: baseDate,
            source: "currency-api",
            rates: preciseRates
        )

        try cache.write(original)
        let restored = try cache.read()

        XCTAssertEqual(restored?.rates["USD"], Decimal(string: "1.16390450"))
        XCTAssertEqual(restored?.rates["RUB"], Decimal(string: "82.47879100"))
        XCTAssertEqual(restored?.rates["JPY"], Decimal(string: "185.47757646"))
    }
}

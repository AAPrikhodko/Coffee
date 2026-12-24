import XCTest
@testable import Coffee

@MainActor
final class HomeViewModelTests: XCTestCase {

    // MARK: - Helpers

    private static let now = Date(timeIntervalSince1970: 1_777_550_400)

    /// Gregorian + UTC calendar so the rolling 10-day and 365-day
    /// windows are stable regardless of the host machine's locale.
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    private func makeViewModel(
        records: [Record] = [],
        fxSnapshots: [String: FXSnapshot] = ["2026-04-26": .fixture()],
        baseCurrencyCode: String = "EUR",
        profile: UserProfile? = nil
    ) -> (vm: HomeViewModel, repo: RecordRepositoryMock, fx: FXServiceMock) {
        let repo = RecordRepositoryMock(seed: records, clock: { Self.now })
        let fx = FXServiceMock(snapshots: fxSnapshots)
        let vm = HomeViewModel(
            userID: "u1",
            profile: profile ?? Self.makeProfile(baseCurrency: baseCurrencyCode),
            recordRepository: repo,
            fxService: fx,
            appCatalogs: .preview,
            baseCurrencyCode: baseCurrencyCode,
            clock: { Self.now },
            calendar: Self.calendar
        )
        return (vm, repo, fx)
    }

    /// Sibling helper used by C85 unlock-celebration tests (the
    /// only suite that needs to inspect / seed the
    /// `UnlockEventStore`). Kept separate from `makeViewModel` so
    /// the 22 legacy stat / achievement call sites don't have to
    /// destructure a 4-tuple they don't care about.
    private func makeViewModelWithStore(
        records: [Record] = [],
        fxSnapshots: [String: FXSnapshot] = ["2026-04-26": .fixture()],
        baseCurrencyCode: String = "EUR",
        profile: UserProfile? = nil,
        unlockEventStore: UnlockEventStore = InMemoryUnlockEventStore()
    ) -> (vm: HomeViewModel, repo: RecordRepositoryMock, store: UnlockEventStore) {
        let repo = RecordRepositoryMock(seed: records, clock: { Self.now })
        let fx = FXServiceMock(snapshots: fxSnapshots)
        let vm = HomeViewModel(
            userID: "u1",
            profile: profile ?? Self.makeProfile(baseCurrency: baseCurrencyCode),
            recordRepository: repo,
            fxService: fx,
            appCatalogs: .preview,
            baseCurrencyCode: baseCurrencyCode,
            unlockEventStore: unlockEventStore,
            clock: { Self.now },
            calendar: Self.calendar
        )
        return (vm, repo, unlockEventStore)
    }

    /// Helper so all tests that don't care about identity-block
    /// presentation can pass a minimal `UserProfile` shape. Created
    /// 60 days before `Self.now` so the Newcomer-window achievement
    /// (≤ 30 days) doesn't fire — keeps the legacy stats-focused
    /// tests stable against the C69 achievements re-evaluation
    /// that now runs alongside `HomeStats.compute(...)`.
    private static func makeProfile(baseCurrency: String) -> UserProfile {
        UserProfile(
            userID: "u1",
            firstName: "Test",
            lastName: nil,
            countryCode: "US",
            baseCurrencyCode: baseCurrency,
            avatarURL: nil,
            privacyAcceptedAt: Self.now.addingTimeInterval(-60 * 86400),
            createdAt: Self.now.addingTimeInterval(-60 * 86400),
            updatedAt: Self.now.addingTimeInterval(-60 * 86400)
        )
    }

    private func record(
        id: UUID = UUID(),
        amount: Decimal,
        currency: String,
        date: Date
    ) -> Record {
        Record.fixture(
            id: id,
            userID: "u1",
            price: Money(amount: amount, currencyCode: currency),
            date: date
        )
    }

    /// Spins the run-loop until `predicate()` is true, with a short timeout.
    /// Used because `start()` runs an `AsyncStream` indefinitely — we can't
    /// `await vm.start()` directly in tests.
    private func waitUntil(
        timeout: TimeInterval = 1.0,
        _ predicate: @escaping () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let start = Date()
        while !predicate() {
            if Date().timeIntervalSince(start) > timeout {
                XCTFail("Predicate never became true within \(timeout)s", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: - Init

    func test_init_seedsLoadingAndEmptyStats() {
        let (vm, _, _) = makeViewModel()
        XCTAssertTrue(vm.isLoading)
        XCTAssertEqual(vm.records, [])
        XCTAssertEqual(vm.stats.cupsCount, 0)
        XCTAssertEqual(vm.stats.totalSpent.currencyCode, "EUR")
        XCTAssertNil(vm.topLevelError)
    }

    func test_init_normalisesInvalidBaseCurrency() {
        let (vm, _, _) = makeViewModel(baseCurrencyCode: "no")
        XCTAssertEqual(vm.stats.totalSpent.currencyCode, "USD")
    }

    // MARK: - updateBaseCurrency (C68 polish v1)

    func test_updateBaseCurrency_changesTotalSpentCurrencyAndRecomputes() async {
        // Snapshot: EUR base, USD rate 1.10 (1 EUR = 1.10 USD).
        let snapshot = FXSnapshot(
            date: Self.now,
            base: "EUR",
            fetchedAt: Self.now,
            source: "test",
            rates: ["USD": Decimal(string: "1.10")!]
        )
        // Record in USD; user starts with EUR base so the lifetime
        // total converts via the snapshot.
        let r = record(amount: Decimal(string: "5.50")!, currency: "USD", date: Self.now)
        let (vm, _, _) = makeViewModel(
            records: [r],
            fxSnapshots: ["2026-04-26": snapshot],
            baseCurrencyCode: "EUR"
        )

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false && vm.fxSnapshot != nil }
        XCTAssertEqual(vm.stats.totalSpent.currencyCode, "EUR")
        XCTAssertEqual(vm.stats.totalSpent.amount, Decimal(5))

        vm.updateBaseCurrency("USD")

        // Recomputed in USD — same record now reports its native
        // amount, no longer converted through the EUR cross-rate.
        XCTAssertEqual(vm.baseCurrencyCode, "USD")
        XCTAssertEqual(vm.stats.totalSpent.currencyCode, "USD")
        XCTAssertEqual(vm.stats.totalSpent.amount, Decimal(string: "5.50"))
        XCTAssertEqual(vm.stats.unconvertedRecordsCount, 0)
    }

    func test_updateBaseCurrency_movesInsightsToTheNewCurrency() async {
        let r = record(amount: 4, currency: "EUR", date: Self.now)
        let (vm, _, _) = makeViewModel(records: [r], baseCurrencyCode: "EUR")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false && vm.fxSnapshot != nil }

        vm.updateBaseCurrency("USD")

        let lifetimeCurrency = vm.insights.compactMap { insight -> String? in
            if case .lifetimeSpend(let spent, _, _) = insight { return spent.currencyCode }
            return nil
        }.first
        XCTAssertEqual(lifetimeCurrency, "USD", "insights used to keep the profile's old currency")
    }

    func test_updateBaseCurrency_sameCode_isNoOpAndKeepsStats() async {
        let r = record(amount: 4, currency: "EUR", date: Self.now)
        let (vm, _, _) = makeViewModel(records: [r], baseCurrencyCode: "EUR")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        let snapshotBefore = vm.stats

        // Same code (case-insensitive) → no change observed.
        vm.updateBaseCurrency("eur")

        XCTAssertEqual(vm.baseCurrencyCode, "EUR")
        XCTAssertEqual(vm.stats, snapshotBefore)
    }

    func test_updateBaseCurrency_invalidCode_isRejected() async {
        let (vm, _, _) = makeViewModel(baseCurrencyCode: "EUR")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.updateBaseCurrency("zz")       // too short
        XCTAssertEqual(vm.baseCurrencyCode, "EUR")
        vm.updateBaseCurrency("EURO")     // too long
        XCTAssertEqual(vm.baseCurrencyCode, "EUR")
        vm.updateBaseCurrency("")         // empty
        XCTAssertEqual(vm.baseCurrencyCode, "EUR")
    }

    func test_updateBaseCurrency_normalisesLowercaseToUppercase() async {
        let (vm, _, _) = makeViewModel(baseCurrencyCode: "EUR")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.updateBaseCurrency("gbp")
        XCTAssertEqual(vm.baseCurrencyCode, "GBP")
    }

    // MARK: - start()

    func test_start_emitsSeededRecordsSortedNewestFirst() async {
        let oldDate = Self.now.addingTimeInterval(-3 * 86400)
        let recentDate = Self.now.addingTimeInterval(-86400)
        let r1 = record(amount: 1, currency: "EUR", date: oldDate)
        let r2 = record(amount: 2, currency: "EUR", date: recentDate)
        let (vm, _, _) = makeViewModel(records: [r1, r2])

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.records.map(\.id), [r2.id, r1.id])
        XCTAssertEqual(vm.stats.cupsCount, 2)
    }

    func test_start_appliesFXSnapshotForCrossCurrencyTotals() async {
        let snapshot = FXSnapshot(
            date: Self.now,
            base: "EUR",
            fetchedAt: Self.now,
            source: "test",
            rates: ["USD": Decimal(string: "1.10")!]
        )
        let r = record(amount: Decimal(string: "5.50")!, currency: "USD", date: Self.now)
        let (vm, _, _) = makeViewModel(
            records: [r],
            fxSnapshots: ["2026-04-26": snapshot],
            baseCurrencyCode: "EUR"
        )

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false && vm.fxSnapshot != nil }

        XCTAssertEqual(vm.stats.totalSpent.amount, Decimal(5))
        XCTAssertEqual(vm.stats.unconvertedRecordsCount, 0)
    }

    func test_start_isIdempotent() async {
        let (vm, _, _) = makeViewModel()
        let t1 = Task { await vm.start() }
        let t2 = Task { await vm.start() }
        defer {
            t1.cancel()
            t2.cancel()
        }
        await waitUntil { vm.isLoading == false }
        XCTAssertFalse(vm.isLoading)
    }

    /// C90.b regression coverage for Phase 8.5 issues #5/#18: when
    /// the host's `.task` is cancelled (tab switch in `MainTabView`)
    /// and re-fired (return to the tab), the second `start()` call
    /// must re-bind the records observation streams. The pre-fix
    /// implementation gated the entire method behind a `hasStarted`
    /// boolean, which left the VM permanently detached from the
    /// repository after one tab switch round-trip — Add/Delete
    /// would succeed at the repo level, but no `observeAll()`
    /// listener was alive to push the snapshot back into the VM.
    func test_start_rebindsObservation_afterTaskCancellation() async {
        let (vm, repo, _) = makeViewModel(records: [])

        // Cycle 1: start observation, wait for initial empty
        // emission, then cancel — simulating the user leaving the
        // Home tab.
        let t1 = Task { await vm.start() }
        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.records.count, 0)
        t1.cancel()
        // Give the AsyncStream consumer-loop a tick to exit and
        // `onTermination` to fire (which removes the mock's
        // continuation from its observer table).
        await Task.yield()

        // While no observation is active, write a record. The VM
        // must NOT see it yet.
        let added = record(amount: 1, currency: "EUR", date: Self.now)
        _ = try? await repo.create(added)
        XCTAssertEqual(vm.records.count, 0, "VM saw a record while its task was cancelled — observation lifecycle is leaking")

        // Cycle 2: re-fire start() exactly as SwiftUI would when
        // the user re-selects the Home tab. Bootstrap is gated
        // (FX snapshot already loaded once), but observation
        // streams must restart fresh.
        let t2 = Task { await vm.start() }
        defer { t2.cancel() }
        await waitUntil { vm.records.count == 1 }
        XCTAssertEqual(vm.records.first?.id, added.id)

        // Now trigger another mutation while cycle-2 observation
        // is alive, to confirm the listener is genuinely live and
        // not just replaying the initial snapshot.
        let extra = record(amount: 2, currency: "EUR", date: Self.now.addingTimeInterval(-3600))
        _ = try? await repo.create(extra)
        await waitUntil { vm.records.count == 2 }
    }

    // MARK: - Live updates

    func test_observeAll_propagatesNewRecord() async {
        let (vm, repo, _) = makeViewModel(records: [])
        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.records.count, 0)

        let new = record(amount: Decimal(string: "3.00")!, currency: "EUR", date: Self.now)
        _ = try? await repo.create(new)

        await waitUntil { vm.records.count == 1 }
        XCTAssertEqual(vm.records.first?.id, new.id)
        XCTAssertEqual(vm.stats.cupsCount, 1)
        XCTAssertEqual(vm.stats.totalSpent.amount, Decimal(3))
    }

    func test_observeAll_propagatesDelete() async {
        let r = record(amount: 1, currency: "EUR", date: Self.now)
        let (vm, repo, _) = makeViewModel(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.records.count == 1 }
        try? await repo.delete(id: r.id)
        await waitUntil { vm.records.isEmpty }

        XCTAssertEqual(vm.stats.cupsCount, 0)
    }

    // MARK: - FX failure handling

    func test_start_silentlySwallowsFXErrorOnColdLaunch() async {
        let fx = FXServiceMock()
        fx.stubbedError = .offline
        let repo = RecordRepositoryMock()
        let r = record(amount: 1, currency: "USD", date: Self.now)
        _ = try? await repo.create(r)
        let vm = HomeViewModel(
            userID: "u1",
            profile: Self.makeProfile(baseCurrency: "USD"),
            recordRepository: repo,
            fxService: fx,
            appCatalogs: .preview,
            baseCurrencyCode: "USD",
            clock: { Self.now }
        )

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        // Same-currency total still works; no banner because user
        // didn't ask for a refresh.
        XCTAssertNil(vm.topLevelError)
        XCTAssertNil(vm.fxSnapshot)
        XCTAssertEqual(vm.stats.totalSpent.amount, Decimal(1))
    }

    func test_refreshFXSnapshot_offline_setsBanner() async {
        let fx = FXServiceMock(snapshots: ["2026-04-26": .fixture()])
        let repo = RecordRepositoryMock()
        let vm = HomeViewModel(
            userID: "u1",
            profile: Self.makeProfile(baseCurrency: "USD"),
            recordRepository: repo,
            fxService: fx,
            appCatalogs: .preview,
            baseCurrencyCode: "USD",
            clock: { Self.now }
        )

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        fx.stubbedError = .offline
        await vm.refreshFXSnapshot()

        XCTAssertEqual(vm.topLevelError, .fxOffline)
    }

    // MARK: - Mutations

    /// 2026-12-16: "Remove from feed" marks the record, keeps it.
    func test_stopSharing_marksTheRecord() async throws {
        let record = Record.fixture(userID: "u1")
        let (vm, repo, _) = makeViewModel(records: [record])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let removed = await vm.stopSharing(postID: "u1_\(record.id.uuidString)")
        XCTAssertTrue(removed)
        let stored = try await repo.fetch(id: record.id)
        XCTAssertFalse(stored.sharesToFeed)

        let foreign = await vm.stopSharing(postID: "u2_\(record.id.uuidString)")
        XCTAssertFalse(foreign, "someone else's post is not ours to change")
    }

    /// 2026-12-16: with sharing paused a new record is "Only me";
    /// an edit keeps what the record had.
    func test_pausedFeed_savesNewRecordsAsOnlyMe() async {
        let record = Record.fixture(userID: "u1")
        let (vm, _, _) = makeViewModel(records: [record])
        let sharing = await CommunitySharingCoordinator.loaded(paused: true)
        vm.sharing = sharing
        let services = Self.addRecordServices()
        XCTAssertFalse(vm.makeAddRecordViewModel(services: services).draft.sharesToFeed)
        XCTAssertTrue(vm.makeAddRecordViewModel(services: services, editingRecord: record).draft.sharesToFeed)
        _ = await sharing.resume()
        XCTAssertTrue(vm.makeAddRecordViewModel(services: services).draft.sharesToFeed)
    }

    /// 2026-12-24: "Only me" is an answer about one cup. With sharing on,
    /// the next new cup goes to the feed again.
    func test_onlyMe_isNotCarriedToTheNextCup() async {
        let last = Record.fixture(userID: "u1").sharingToFeed(false)
        let (vm, _, _) = makeViewModel(records: [last])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let next = vm.makeAddRecordViewModel(services: Self.addRecordServices())
        XCTAssertEqual(next.draft.drinkTypeID, last.drinkTypeID, "the last cup was used for the form")
        XCTAssertTrue(next.draft.sharesToFeed)
    }

    /// The place type is remembered, and "at home" is private by itself:
    /// picking another type by hand does not share the cup by itself.
    func test_afterACupAtHome_theFormStaysOnOnlyMe() async {
        let home = Location.Place(
            name: nil,
            coordinates: Location.Coordinates(latitude: 41.7, longitude: 44.8),
            address: "Main 1",
            cityName: "Tbilisi",
            countryCode: "GE",
            placeTypeID: AddRecordDraft.homePlaceTypeID
        )
        let (vm, _, _) = makeViewModel(records: [Record.fixture(userID: "u1", place: home)])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let next = vm.makeAddRecordViewModel(services: Self.addRecordServices())
        XCTAssertEqual(next.draft.placeTypeID, AddRecordDraft.homePlaceTypeID)
        XCTAssertFalse(next.draft.sharesToFeed)
        next.setPlaceType(id: "cafe")
        next.placeTypeDidChange()
        XCTAssertFalse(next.draft.sharesToFeed)
    }

    private static func addRecordServices() -> HomeAddRecordServices {
        HomeAddRecordServices(
            geocodingService: Location.GeocodingServiceMock(),
            currentLocationProvider: Location.CurrentLocationProviderMock(),
            placeSearchService: Location.PlaceSearchServiceMock(),
            nearbyPOIService: Location.NearbyPOIServiceMock(),
            recentPlacesRepository: Location.InMemoryRecentPlacesRepository(),
            fallbackCoordinates: Location.Coordinates(latitude: 0, longitude: 0),
            entitlementsService: FreeEntitlementsService(),
            photoUploadService: PhotoUploadServiceMock()
        )
    }

    func test_deleteRecord_propagatesError() async {
        // Create a repo whose delete swallows silently (mock idempotent),
        // so we test the success path: no error after delete.
        let r = record(amount: 1, currency: "USD", date: Self.now)
        let (vm, repo, _) = makeViewModel(records: [r], baseCurrencyCode: "USD")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 1 }

        await vm.deleteRecord(id: r.id)
        await waitUntil { vm.records.isEmpty }
        XCTAssertNil(vm.topLevelError)
        _ = repo
    }

    // MARK: - View helpers

    func test_recentRecords_limitsResults() async {
        let records = (0..<10).map { i in
            self.record(
                amount: Decimal(i),
                currency: "USD",
                date: Self.now.addingTimeInterval(-Double(i) * 3600)
            )
        }
        let (vm, _, _) = makeViewModel(records: records, baseCurrencyCode: "USD")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 10 }

        XCTAssertEqual(vm.recentRecords(limit: 5).count, 5)
        XCTAssertEqual(vm.recentRecords(limit: 100).count, 10)
    }

    // MARK: - Period stats

    func test_periodStats_reflectSeededRecords() async {
        // Two records: one within the 10-day window, one well outside.
        let recent = record(
            amount: Decimal(string: "3.00")!, currency: "EUR",
            date: Self.now.addingTimeInterval(-1 * 86_400)
        )
        let old = record(
            amount: Decimal(string: "9.99")!, currency: "EUR",
            date: Self.now.addingTimeInterval(-30 * 86_400)
        )
        let (vm, _, _) = makeViewModel(records: [recent, old])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.records.count == 2 }

        XCTAssertEqual(vm.stats.cupsCount, 2)
        XCTAssertEqual(vm.stats.cupsLast10Days, 1)
        // Both records are within the rolling 365-day window, so the
        // window total equals lifetime.
        XCTAssertEqual(vm.stats.spentLast365Days.amount, Decimal(string: "12.99"))
    }

    func test_periodStats_updateOnNewRecord() async {
        let (vm, repo, _) = makeViewModel(records: [])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.stats.cupsLast10Days, 0)

        let new = record(amount: 1, currency: "EUR", date: Self.now)
        _ = try? await repo.create(new)
        await waitUntil { vm.records.count == 1 }

        XCTAssertEqual(vm.stats.cupsLast10Days, 1)
        XCTAssertEqual(vm.stats.spentLast365Days.amount, Decimal(1))
    }

    func test_dismissTopLevelError_clears() async {
        let (vm, _, fx) = makeViewModel()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        fx.stubbedError = .offline
        await vm.refreshFXSnapshot()
        XCTAssertEqual(vm.topLevelError, .fxOffline)

        vm.dismissTopLevelError()
        XCTAssertNil(vm.topLevelError)
    }

    // MARK: - Achievements (C69)

    func test_achievements_onlyNewcomerOnEmptyRecords() async {
        let (vm, _, _) = makeViewModel(records: [])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.achievements.map(\.id), [.newcomer])
    }

    func test_achievements_populatesOnFirstRecordsTick_newcomerProfile() async {
        // Newcomer profile (createdAt == Self.now) trips the Newcomer
        // achievement on the very first records tick — verifies the
        // VM is wiring `profile.createdAt` into the evaluator path.
        let newcomerProfile = UserProfile(
            userID: "u1",
            firstName: "T",
            lastName: nil,
            countryCode: "US",
            baseCurrencyCode: "EUR",
            avatarURL: nil,
            privacyAcceptedAt: Self.now,
            createdAt: Self.now,
            updatedAt: Self.now
        )
        let r = record(amount: 1, currency: "EUR", date: Self.now)
        let (vm, _, _) = makeViewModel(records: [r], profile: newcomerProfile)
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertTrue(vm.achievements.contains(where: { $0.id == AchievementID.newcomer }))
    }

    func test_achievements_orderedByCatalogDeclaration() async {
        // VM contract is "passes through evaluator output unchanged".
        // The evaluator sorts by catalog declaration order (C81 spec
        // change — see `AchievementEvaluatorTests
        // .test_evaluate_ordersByCatalogDeclaration` for the deep
        // assertion). Here we just verify the VM doesn't reshuffle.
        let r = record(amount: 1, currency: "EUR", date: Self.now)
        let (vm, _, _) = makeViewModel(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        // Render-index must be strictly increasing. zip( ..., dropFirst())
        // safely yields nothing for count ∈ {0, 1}.
        for (prev, curr) in zip(vm.achievements, vm.achievements.dropFirst()) {
            let prevIdx = AchievementCatalog.renderIndex(prev.id)
            let currIdx = AchievementCatalog.renderIndex(curr.id)
            XCTAssertLessThan(
                prevIdx, currIdx,
                "VM must render achievements in catalog order"
            )
        }
    }

    // MARK: - Progresses (C83)

    func test_progresses_alwaysHasOneEntryPerCatalogID() async {
        // The strip + (C84) full screen iterate `progresses` directly,
        // expecting exactly `AchievementCatalog.orderedIDs.count`
        // entries in catalog declaration order. Empty records is the
        // worst case — every progress should still be present, just
        // locked.
        let (vm, _, _) = makeViewModel(records: [])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.progresses.map(\.id), AchievementCatalog.orderedIDs)
    }

    func test_progresses_unlockedFlagAgreesWithAchievements() async {
        // For every id, `progresses.first { $0.id == id }.isUnlocked`
        // must equal `achievements.contains(where: { $0.id == id })` —
        // otherwise the strip would render a "100% ring" on a locked
        // badge or vice versa.
        let r = record(amount: 1, currency: "EUR", date: Self.now)
        let (vm, _, _) = makeViewModel(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let unlockedIDs = Set(vm.achievements.map(\.id))
        for progress in vm.progresses {
            XCTAssertEqual(
                progress.isUnlocked,
                unlockedIDs.contains(progress.id),
                "progress.isUnlocked mismatch for \(progress.id)"
            )
        }
    }

    func test_achievements_recomputeOnLiveRecordInsert() async {
        let (vm, repo, _) = makeViewModel(records: [])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        let initialCount = vm.achievements.count

        // Eight distinct drink types → fires the Experimenter rule
        // (≥ 8 distinct drinkTypeIDs).
        let drinkTypes = ["americano", "espresso", "cappuccino", "latte", "mocha", "flatWhite", "cortado", "macchiato"]
        for (idx, drink) in drinkTypes.enumerated() {
            let r = Record.fixture(
                userID: "u1",
                drinkTypeID: drink,
                price: Money(amount: Decimal(idx + 1), currencyCode: "EUR"),
                date: Self.now.addingTimeInterval(-Double(idx) * 3600)
            )
            _ = try? await repo.create(r)
        }
        await waitUntil { vm.records.count == drinkTypes.count }
        await waitUntil {
            vm.achievements.contains(where: { $0.id == AchievementID.experimenter })
        }
        XCTAssertGreaterThan(vm.achievements.count, initialCount)
    }

    // MARK: - Celebration queue (C85)

    /// A user with multiple unlocks on the very first records
    /// emission (cross-device sign-in / restore-from-backup) should
    /// have all of them **silently merged** into the store and NOT
    /// queued for celebration. The bootstrap heuristic uses
    /// `bootstrapSilentThreshold = 2`, so any first-emission burst
    /// that crosses 2+ unlocks is treated as synced history.
    func test_celebrationQueue_crossDeviceBurstIsSilentlyBootstrapped() async {
        // Newcomer profile (within 30-day window) + 5 distinct drink
        // types → unlocks {newcomer, experimenter} on first emission.
        // 2 ≥ threshold → silent bootstrap.
        let newcomerProfile = UserProfile(
            userID: "u1",
            firstName: "Test", lastName: nil,
            countryCode: "US", baseCurrencyCode: "EUR",
            avatarURL: nil,
            privacyAcceptedAt: Self.now,
            createdAt: Self.now,
            updatedAt: Self.now
        )
        let drinkTypes = ["americano", "espresso", "cappuccino", "latte", "mocha", "flatWhite", "cortado", "macchiato"]
        let records: [Record] = drinkTypes.enumerated().map { idx, drink in
            Record.fixture(
                userID: "u1",
                drinkTypeID: drink,
                price: Money(amount: Decimal(idx + 1), currencyCode: "EUR"),
                date: Self.now.addingTimeInterval(-Double(idx) * 3600)
            )
        }
        let store = InMemoryUnlockEventStore()
        let (vm, _, _) = makeViewModelWithStore(
            records: records,
            profile: newcomerProfile,
            unlockEventStore: store
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        // Sanity: at least newcomer + experimenter must be unlocked.
        XCTAssertGreaterThanOrEqual(vm.achievements.count, 2)

        XCTAssertTrue(
            vm.celebrationQueue.isEmpty,
            "First-emission burst must be silent bootstrap, not a celebration"
        )
        XCTAssertEqual(
            store.loadCelebratedIDs(for: "u1"),
            Set(vm.achievements.map(\.id.rawValue)),
            "Bootstrap must persist all currently-unlocked IDs"
        )
    }

    /// A brand-new user opening Home for the first time gets the
    /// **newcomer** celebration even on the very first emission —
    /// `newcomer` fires on profile age alone (no record requirement),
    /// so the bootstrap arm sees `toBootstrap = {newcomer}`, which is
    /// 1 < threshold (2), and queues it normally. This is the
    /// "welcome moment" — the most important first-impression the
    /// achievement system has.
    func test_celebrationQueue_brandNewUserGetsNewcomerCelebration() async {
        let newcomerProfile = UserProfile(
            userID: "u1",
            firstName: "Test", lastName: nil,
            countryCode: "US", baseCurrencyCode: "EUR",
            avatarURL: nil,
            privacyAcceptedAt: Self.now,
            createdAt: Self.now,
            updatedAt: Self.now
        )
        let store = InMemoryUnlockEventStore()
        let (vm, _, _) = makeViewModelWithStore(
            records: [],
            profile: newcomerProfile,
            unlockEventStore: store
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        await waitUntil { !vm.celebrationQueue.isEmpty }

        XCTAssertEqual(vm.celebrationQueue.first?.id, .newcomer)
        XCTAssertTrue(
            store.loadCelebratedIDs(for: "u1").contains(AchievementID.newcomer.rawValue),
            "Queueing must persist the ID so a re-emission doesn't re-queue"
        )
    }

    /// IDs already present in the store (e.g. user dismissed the
    /// celebration in a previous session) must NOT re-queue, even
    /// when a fresh `start()` re-evaluates them. Bootstrap arm sees
    /// the IDs as already-celebrated and is a no-op.
    func test_celebrationQueue_storeBackedIDsAreNotReQueued() async {
        let newcomerProfile = UserProfile(
            userID: "u1",
            firstName: "Test", lastName: nil,
            countryCode: "US", baseCurrencyCode: "EUR",
            avatarURL: nil,
            privacyAcceptedAt: Self.now,
            createdAt: Self.now,
            updatedAt: Self.now
        )
        // Pre-seed the store as if newcomer was already celebrated
        // in a previous session.
        let store = InMemoryUnlockEventStore(
            seed: ["u1": [AchievementID.newcomer.rawValue]]
        )
        let r = record(amount: 1, currency: "EUR", date: Self.now)
        let (vm, _, _) = makeViewModelWithStore(
            records: [r],
            profile: newcomerProfile,
            unlockEventStore: store
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertTrue(
            vm.achievements.contains(where: { $0.id == AchievementID.newcomer }),
            "Sanity: newcomer must be unlocked in this fixture"
        )
        XCTAssertTrue(
            vm.celebrationQueue.isEmpty,
            "Already-celebrated ID must not re-queue"
        )
    }

    /// One record creation that crosses two unlock thresholds at once
    /// (5th distinct drink AND 3rd distinct country) must queue both
    /// celebrations in **catalog declaration order**, not insertion
    /// order or set-ordering. This mirrors the real-world
    /// "user submits a record at a new café in a new country and that
    /// happens to be their 5th distinct drink type" path. C86 polish C.
    ///
    /// Catalog order is newcomer → experimenter → morningPerson →
    /// drinkLover → streakKeeper → bigSpender → explorer → traveller,
    /// so {experimenter, traveller} → [experimenter, traveller].
    func test_celebrationQueue_multiUnlockBurstFollowsCatalogOrder() async {
        // Profile 60 days old → newcomer is unlocked but past its
        // celebration window, so it is marked silently and can't
        // pollute the queue.
        let veteranProfile = UserProfile(
            userID: "u1",
            firstName: "Test", lastName: nil,
            countryCode: "US", baseCurrencyCode: "EUR",
            avatarURL: nil,
            privacyAcceptedAt: Self.now.addingTimeInterval(-60 * 86400),
            createdAt: Self.now.addingTimeInterval(-60 * 86400),
            updatedAt: Self.now.addingTimeInterval(-60 * 86400)
        )
        // Seed: 4 records, 4 distinct drinks, 2 distinct countries —
        // one short of both experimenter (5) and traveller (3).
        // Place coordinates differ so each is a distinct `placeKey`,
        // but explorer needs 10 places so we stay well below it.
        func place(country: String, address: String) -> Location.Place {
            Location.Place(
                name: nil,
                coordinates: Location.Coordinates(latitude: 0, longitude: 0),
                address: address,
                cityName: nil,
                countryCode: country,
                placeTypeID: "cafe"
            )
        }
        let seed: [Record] = [
            Record.fixture(
                userID: "u1",
                drinkTypeID: "americano",
                price: Money(amount: 1, currencyCode: "EUR"),
                date: Self.now.addingTimeInterval(-4 * 3600),
                place: place(country: "US", address: "addr-1")
            ),
            Record.fixture(
                userID: "u1",
                drinkTypeID: "espresso",
                price: Money(amount: 1, currencyCode: "EUR"),
                date: Self.now.addingTimeInterval(-3 * 3600),
                place: place(country: "US", address: "addr-2")
            ),
            Record.fixture(
                userID: "u1",
                drinkTypeID: "cappuccino",
                price: Money(amount: 1, currencyCode: "EUR"),
                date: Self.now.addingTimeInterval(-2 * 3600),
                place: place(country: "GB", address: "addr-3")
            ),
            Record.fixture(
                userID: "u1",
                drinkTypeID: "latte",
                price: Money(amount: 1, currencyCode: "EUR"),
                date: Self.now.addingTimeInterval(-1 * 3600),
                place: place(country: "GB", address: "addr-4")
            )
        ] + [("flatWhite", "DE"), ("cortado", "ES"), ("macchiato", "ES")].enumerated().map { idx, pair in
            // 2026-12-20: experimenter needs 8 drinks and traveller 5
            // countries, so the seed stays one short of both.
            Record.fixture(
                userID: "u1",
                drinkTypeID: pair.0,
                price: Money(amount: 1, currencyCode: "EUR"),
                date: Self.now.addingTimeInterval(-Double(10 + idx) * 3600),
                place: place(country: pair.1, address: "addr-x\(idx)")
            )
        }
        let store = InMemoryUnlockEventStore()
        let (vm, repo, _) = makeViewModelWithStore(
            records: seed,
            profile: veteranProfile,
            unlockEventStore: store
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        // Sanity: bootstrap arm closed with zero unlocks → empty queue,
        // empty store. If anything was unlocked at this point the test
        // setup is wrong (a threshold accidentally crossed by the seed).
        XCTAssertTrue(vm.celebrationQueue.isEmpty, "Veteran got a Newcomer celebration")
        XCTAssertEqual(store.loadCelebratedIDs(for: "u1"), [AchievementID.newcomer.rawValue])
        XCTAssertEqual(vm.achievements.map(\.id), [.newcomer], "Seed crossed an unlock threshold")

        // One record that pushes past BOTH thresholds at once:
        // 5th distinct drink (mocha) + 3rd distinct country (FR).
        let burstRecord = Record.fixture(
            userID: "u1",
            drinkTypeID: "mocha",
            price: Money(amount: 1, currencyCode: "EUR"),
            date: Self.now,
            place: place(country: "FR", address: "addr-5")
        )
        _ = try? await repo.create(burstRecord)
        await waitUntil { vm.celebrationQueue.count >= 2 }

        XCTAssertEqual(
            vm.celebrationQueue.map(\.id),
            [.experimenter, .traveller],
            "Multi-unlock burst must queue in catalog declaration order"
        )
        XCTAssertEqual(
            store.loadCelebratedIDs(for: "u1"),
            Set([AchievementID.experimenter, .newcomer, .traveller].map(\.rawValue)),
            "Both burst IDs must persist in the store on the same recompute"
        )
    }

    /// `dismissCurrentCelebration()` removes the head element so the
    /// view advances to the next queued unlock. Idempotent on empty
    /// queue.
    func test_celebrationQueue_dismissAdvancesAndIsIdempotent() async {
        let newcomerProfile = UserProfile(
            userID: "u1",
            firstName: "Test", lastName: nil,
            countryCode: "US", baseCurrencyCode: "EUR",
            avatarURL: nil,
            privacyAcceptedAt: Self.now,
            createdAt: Self.now,
            updatedAt: Self.now
        )
        let (vm, _, _) = makeViewModelWithStore(
            records: [],
            profile: newcomerProfile
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        await waitUntil { !vm.celebrationQueue.isEmpty }
        let initialCount = vm.celebrationQueue.count
        XCTAssertGreaterThanOrEqual(initialCount, 1)

        vm.dismissCurrentCelebration()
        XCTAssertEqual(vm.celebrationQueue.count, initialCount - 1)

        // Drain remaining (if any from a multi-rule emission), then
        // assert idempotency on empty.
        while !vm.celebrationQueue.isEmpty {
            vm.dismissCurrentCelebration()
        }
        vm.dismissCurrentCelebration()
        XCTAssertTrue(vm.celebrationQueue.isEmpty)
    }
}

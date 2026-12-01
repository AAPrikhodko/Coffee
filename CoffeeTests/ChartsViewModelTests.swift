import XCTest
@testable import Coffee

@MainActor
final class ChartsViewModelTests: XCTestCase {

    // MARK: - Reference dates

    /// 2026-04-30T12:00:00Z. Aligns with `ChartsPeriodTests` /
    /// `ChartsStatsTests` so all pure-core fixtures share a `now`.
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)
    /// Far in the past so registration floor never collides with
    /// the period boundaries we're testing.
    private static let registeredAt = Date(timeIntervalSince1970: 1_577_836_800) // 2020-01-01

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1
        return cal
    }()

    // MARK: - Builder helpers

    private func makeVM(
        records: [Record] = [],
        customSizes: [UserDrinkSize] = [],
        customTypes: [UserDrinkType] = [],
        snapshots: [String: FXSnapshot] = ["2026-04-30": .fixture()],
        baseCurrencyCode: String = "EUR",
        preferences: ChartsPreferences = InMemoryChartsPreferences()
    ) -> (vm: ChartsViewModel, repo: RecordRepositoryMock, fx: FXServiceMock, sizes: InMemoryUserDrinkSizeRepository, types: InMemoryUserDrinkTypeRepository, prefs: ChartsPreferences) {
        let repo = RecordRepositoryMock(seed: records, clock: { Self.now })
        let fx = FXServiceMock(snapshots: snapshots)
        let sizes = InMemoryUserDrinkSizeRepository(seed: customSizes.isEmpty ? [:] : ["u1": customSizes])
        let types = InMemoryUserDrinkTypeRepository(seed: customTypes.isEmpty ? [:] : ["u1": customTypes])
        let vm = ChartsViewModel(
            userID: "u1",
            registeredAt: Self.registeredAt,
            recordRepository: repo,
            userDrinkSizeRepository: sizes,
            userDrinkTypeRepository: types,
            fxService: fx,
            appCatalogs: .preview,
            preferences: preferences,
            baseCurrencyCode: baseCurrencyCode,
            clock: { Self.now },
            calendar: Self.calendar
        )
        return (vm, repo, fx, sizes, types, preferences)
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d; comps.hour = hour
        return Self.calendar.date(from: comps)!
    }

    private func place(country: String? = "US", city: String? = "Boston") -> Location.Place {
        Location.Place(
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: "addr",
            cityName: city,
            countryCode: country,
            placeTypeID: "cafe"
        )
    }

    private func record(
        drinkTypeID: String = "americano",
        drinkSizeID: String = "ml250",
        amount: Decimal = 4,
        currency: String = "EUR",
        date: Date,
        country: String? = "US",
        city: String? = "Boston"
    ) -> Record {
        Record.fixture(
            userID: "u1",
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: Money(amount: amount, currencyCode: currency),
            date: date,
            place: place(country: country, city: city)
        )
    }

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

    func test_init_defaultsAndIdleState() {
        let (vm, _, _, _, _, _) = makeVM()
        XCTAssertEqual(vm.period, .thisMonth)
        XCTAssertEqual(vm.measure, .spent)
        XCTAssertEqual(vm.groupBy, .drinkType)
        XCTAssertEqual(vm.chartType, .donut)
        XCTAssertTrue(vm.activeFilters.isEmpty)
        XCTAssertEqual(vm.availableGroupBys, [.drinkType, .country])
        XCTAssertTrue(vm.isLoading)
        XCTAssertEqual(vm.stats.totalValue, 0)
        XCTAssertEqual(vm.stats.baseCurrencyCode, "EUR")
        XCTAssertNil(vm.previousStats)
        XCTAssertNil(vm.topLevelError)
    }

    func test_init_normalisesInvalidBaseCurrency() {
        let (vm, _, _, _, _, _) = makeVM(baseCurrencyCode: "no")
        XCTAssertEqual(vm.stats.baseCurrencyCode, "USD")
    }

    // MARK: - updateBaseCurrency (C68 polish v1)

    func test_updateBaseCurrency_recomputesStatsAgainstCachedSnapshot() async {
        // EUR base snapshot, USD rate 1.10.
        let snapshot = FXSnapshot(
            date: Self.now,
            base: "EUR",
            fetchedAt: Self.now,
            source: "test",
            rates: ["USD": Decimal(string: "1.10")!]
        )
        let r = record(
            amount: Decimal(string: "5.50")!,
            currency: "USD",
            date: Self.now
        )
        let (vm, _, _, _, _, _) = makeVM(
            records: [r],
            snapshots: ["2026-04-30": snapshot],
            baseCurrencyCode: "EUR"
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false && vm.fxSnapshot != nil }

        XCTAssertEqual(vm.stats.baseCurrencyCode, "EUR")

        vm.updateBaseCurrency("USD")

        XCTAssertEqual(vm.baseCurrencyCode, "USD")
        XCTAssertEqual(vm.stats.baseCurrencyCode, "USD")
    }

    func test_updateBaseCurrency_sameCode_isNoOp() async {
        let (vm, _, _, _, _, _) = makeVM(baseCurrencyCode: "EUR")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        let before = vm.stats

        vm.updateBaseCurrency("eur")  // same after uppercase

        XCTAssertEqual(vm.baseCurrencyCode, "EUR")
        XCTAssertEqual(vm.stats, before)
    }

    func test_updateBaseCurrency_invalidCode_isRejected() async {
        let (vm, _, _, _, _, _) = makeVM(baseCurrencyCode: "EUR")
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.updateBaseCurrency("zz")
        XCTAssertEqual(vm.baseCurrencyCode, "EUR")
        vm.updateBaseCurrency("EURO")
        XCTAssertEqual(vm.baseCurrencyCode, "EUR")
        vm.updateBaseCurrency("")
        XCTAssertEqual(vm.baseCurrencyCode, "EUR")
    }

    // MARK: - Smart-default period

    func test_smartDefault_withRecordsInThisMonth_keepsThisMonth() async {
        // 2026-04-30 → April 2026 records present.
        let r = record(date: date(2026, 4, 15))
        let (vm, _, _, _, _, _) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.period, .thisMonth)
        XCTAssertEqual(vm.stats.recordsInPeriod, 1)
    }

    func test_smartDefault_withNoRecordsInThisMonth_fallsBackToAllTime() async {
        // Records exist but none in April 2026.
        let r1 = record(date: date(2026, 1, 10))
        let r2 = record(date: date(2026, 2, 12))
        let (vm, _, _, _, _, _) = makeVM(records: [r1, r2])

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.period, .allTime)
        XCTAssertEqual(vm.stats.recordsInPeriod, 2)
    }

    func test_smartDefault_emptyRepository_keepsThisMonth() async {
        let (vm, _, _, _, _, _) = makeVM(records: [])

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.period, .thisMonth)
        XCTAssertEqual(vm.stats.recordsInPeriod, 0)
    }

    // MARK: - Persistence on start()

    func test_start_hydratesAllFieldsFromPreferences() async {
        let saved = ChartsPreferenceState(
            period: .thisYear,
            measure: .cups,
            groupBy: .country,
            chartType: .bar,
            activeFilters: [ChartsFilter(kind: .drinkType, value: "latte")]
        )
        let prefs = InMemoryChartsPreferences(initial: saved)
        let r = record(drinkTypeID: "latte", date: date(2026, 4, 1))
        let (vm, _, _, _, _, _) = makeVM(records: [r], preferences: prefs)

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.period, .thisYear)
        XCTAssertEqual(vm.measure, .cups)
        XCTAssertEqual(vm.chartType, .bar)
        XCTAssertEqual(vm.activeFilters.map(\.value), ["latte"])
        // groupBy=.country is available because drinkType is filtered.
        XCTAssertEqual(vm.groupBy, .country)
    }

    func test_start_savedPeriodOverridesSmartDefault() async {
        // No April records → smart default would pick .allTime.
        // Saved period .thisMonth must win.
        let saved = ChartsPreferenceState(period: .thisMonth)
        let prefs = InMemoryChartsPreferences(initial: saved)
        let r = record(date: date(2026, 1, 10))
        let (vm, _, _, _, _, _) = makeVM(records: [r], preferences: prefs)

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.period, .thisMonth)
    }

    func test_start_persistedFiltersAreNormalised() async {
        // City without country should be stripped on load.
        let saved = ChartsPreferenceState(
            activeFilters: [ChartsFilter(kind: .city, value: "Paris")]
        )
        let prefs = InMemoryChartsPreferences(initial: saved)
        let (vm, _, _, _, _, _) = makeVM(preferences: prefs)

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertTrue(vm.activeFilters.isEmpty)
    }

    func test_start_persistedGroupByFallsBackIfUnavailable() async {
        // Saved groupBy=.city but no country filter → city not
        // available → fall back to .drinkType.
        let saved = ChartsPreferenceState(groupBy: .city)
        let prefs = InMemoryChartsPreferences(initial: saved)
        let (vm, _, _, _, _, _) = makeVM(preferences: prefs)

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.groupBy, .drinkType)
    }

    // MARK: - setPeriod / navigation

    func test_setPeriod_persistsAndRecomputes() async {
        let r = record(date: date(2026, 4, 15))
        let (vm, _, _, _, _, prefs) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.allTime)
        XCTAssertEqual(vm.period, .allTime)
        XCTAssertEqual(prefs.loadAll().period, .allTime)
        XCTAssertNil(vm.previousStats) // .allTime has no .previous(...)
    }

    func test_goToPreviousPeriod_shiftsBack() async {
        let (vm, _, _, _, _, _) = makeVM()

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        vm.goToPreviousPeriod()

        // Previous of .thisMonth (April 2026) is March 2026 as
        // .custom range.
        if case let .custom(start, _) = vm.period {
            let comps = Self.calendar.dateComponents([.year, .month], from: start)
            XCTAssertEqual(comps.year, 2026)
            XCTAssertEqual(comps.month, 3)
        } else {
            XCTFail("Expected .custom period after going back")
        }
    }

    func test_goToNextPeriod_capsAtNow() async {
        let (vm, _, _, _, _, _) = makeVM()

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        vm.goToNextPeriod() // .next(.thisMonth) is nil — at "now" already
        XCTAssertEqual(vm.period, .thisMonth)
    }

    func test_resetPeriodToDefault_recomputesFallback() async {
        // Records only outside April → smart default chose .allTime,
        // user moves period, resets, smart default re-applies.
        let r = record(date: date(2026, 1, 10))
        let (vm, _, _, _, _, _) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.period, .allTime)
        vm.setPeriod(.thisMonth)
        XCTAssertEqual(vm.period, .thisMonth)

        vm.resetPeriodToDefault()
        XCTAssertEqual(vm.period, .allTime)
    }

    // MARK: - setMeasure / setGroupBy / setChartType

    func test_setMeasure_persistsAndRecomputes() async {
        let r = record(date: date(2026, 4, 15))
        let (vm, _, _, _, _, prefs) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setMeasure(.cups)
        XCTAssertEqual(vm.measure, .cups)
        XCTAssertEqual(vm.stats.measure, .cups)
        XCTAssertEqual(prefs.loadAll().measure, .cups)
    }

    func test_setGroupBy_unavailableFallsBackAndReturnsResolved() async {
        let (vm, _, _, _, _, _) = makeVM()

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        // .city not available without exactly-one country filter.
        let resolved = vm.setGroupBy(.city)
        XCTAssertEqual(resolved, .drinkType)
        XCTAssertEqual(vm.groupBy, .drinkType)
    }

    func test_setChartType_persistsWithoutChangingStats() async {
        let r = record(date: date(2026, 4, 15))
        let (vm, _, _, _, _, prefs) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let before = vm.stats
        vm.setChartType(.bar)

        XCTAssertEqual(vm.chartType, .bar)
        XCTAssertEqual(prefs.loadAll().chartType, .bar)
        XCTAssertEqual(vm.stats, before)
    }

    // MARK: - Filters

    func test_applyFilter_advancesGroupBy_drillDownChain() async {
        let r1 = record(drinkTypeID: "latte", date: date(2026, 4, 15), country: "US", city: "Boston")
        let r2 = record(drinkTypeID: "espresso", date: date(2026, 4, 16), country: "US", city: "NYC")
        let (vm, _, _, _, _, _) = makeVM(records: [r1, r2])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.groupBy, .drinkType)
        // Filter on latte → groupBy advances to country (drillDown).
        vm.applyFilter(ChartsFilter(kind: .drinkType, value: "latte"))
        XCTAssertEqual(vm.activeFilters.map(\.value), ["latte"])
        XCTAssertEqual(vm.groupBy, .country)
        XCTAssertEqual(vm.availableGroupBys, [.country])

        // Then country=US → groupBy advances to city.
        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))
        XCTAssertEqual(vm.groupBy, .city)
        XCTAssertEqual(vm.availableGroupBys, [.city])
    }

    func test_applyFilter_replacesSameKind() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))
        vm.applyFilter(ChartsFilter(kind: .country, value: "ES"))

        XCTAssertEqual(vm.activeFilters.count, 1)
        XCTAssertEqual(vm.activeFilters.first?.value, "ES")
    }

    func test_removeFilter_cascadesCountryToCity() async {
        let r = record(date: date(2026, 4, 15), country: "US", city: "Boston")
        let (vm, _, _, _, _, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))
        vm.applyFilter(ChartsFilter(kind: .city, value: "Boston"))
        XCTAssertEqual(vm.activeFilters.count, 2)

        vm.removeFilter(ChartsFilter(kind: .country, value: "US"))
        XCTAssertTrue(vm.activeFilters.isEmpty)
    }

    func test_removeFilter_resolvesUnavailableGroupBy() async {
        let r = record(date: date(2026, 4, 15), country: "US", city: "Boston")
        let (vm, _, _, _, _, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))
        XCTAssertEqual(vm.groupBy, .city)

        // Remove country → city not available → groupBy resolves to
        // drinkType (or country, whichever is first available).
        vm.removeFilter(ChartsFilter(kind: .country, value: "US"))
        XCTAssertNotEqual(vm.groupBy, .city)
        XCTAssertTrue(vm.availableGroupBys.contains(vm.groupBy))
    }

    func test_clearFilters_emptiesAndResetsGroupBy() async {
        let (vm, _, _, _, _, prefs) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))
        vm.clearFilters()

        XCTAssertTrue(vm.activeFilters.isEmpty)
        XCTAssertEqual(vm.availableGroupBys, [.drinkType, .country])
        XCTAssertTrue(prefs.loadAll().activeFilters.isEmpty)
    }

    // MARK: - preferredGroupBy / removeFilter restoration

    func test_setGroupBy_stampsPreferred() async {
        let (vm, _, _, _, _, prefs) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.preferredGroupBy, .drinkType)
        vm.setGroupBy(.country)
        XCTAssertEqual(vm.preferredGroupBy, .country)
        XCTAssertEqual(vm.groupBy, .country)
        XCTAssertEqual(prefs.loadAll().preferredGroupBy, .country)
    }

    func test_applyFilter_doesNotChangePreferred() async {
        // User picked Coffee (default), then drilled in by filtering
        // a drink type. preferredGroupBy must stay on `.drinkType`
        // even though active groupBy cascades to `.country`.
        let r = record(drinkTypeID: "espresso", date: date(2026, 4, 15), country: "US")
        let (vm, _, _, _, _, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.preferredGroupBy, .drinkType)
        vm.applyFilter(ChartsFilter(kind: .drinkType, value: "espresso"))
        XCTAssertEqual(vm.groupBy, .country) // cascaded
        XCTAssertEqual(vm.preferredGroupBy, .drinkType) // intent intact
    }

    func test_removeFilter_restoresPreferredWhenAvailable() async {
        // User picked Coffee, applied an Americano filter (groupBy
        // cascades to Country), then removed the filter — Coffee
        // should be back, not Country.
        let r = record(drinkTypeID: "americano", date: date(2026, 4, 15), country: "US")
        let (vm, _, _, _, _, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let americano = ChartsFilter(kind: .drinkType, value: "americano")
        vm.applyFilter(americano)
        XCTAssertEqual(vm.groupBy, .country)

        vm.removeFilter(americano)
        XCTAssertEqual(vm.groupBy, .drinkType)
        XCTAssertEqual(vm.preferredGroupBy, .drinkType)
    }

    func test_removeFilter_keepsCascadeWhenPreferredStillUnavailable() async {
        // User picked Country, then Country=US (cascade → City), then
        // City=Boston (cascade → drinkType, since City got hidden too).
        // Removing City restores… nothing — preferredGroupBy is
        // still hidden by the country filter, so groupBy stays on
        // drinkType (the resolved fallback).
        let r = record(drinkTypeID: "latte", date: date(2026, 4, 15), country: "US", city: "Boston")
        let (vm, _, _, _, _, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setGroupBy(.country)
        XCTAssertEqual(vm.preferredGroupBy, .country)

        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))
        XCTAssertEqual(vm.groupBy, .city) // chain advance
        let cityFilter = ChartsFilter(kind: .city, value: "Boston")
        vm.applyFilter(cityFilter)
        XCTAssertEqual(vm.groupBy, .drinkType) // resolved (city consumed)

        vm.removeFilter(cityFilter)
        // country filter still active → .country preferred is hidden,
        // groupBy keeps the resolved fallback (.city is back though,
        // since 1 country filter active and no city filter now).
        XCTAssertEqual(vm.preferredGroupBy, .country)
        XCTAssertNotEqual(vm.groupBy, .country) // .country still hidden
    }

    func test_clearFilters_restoresPreferred() async {
        let r = record(drinkTypeID: "americano", date: date(2026, 4, 15))
        let (vm, _, _, _, _, _) = makeVM(records: [r])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setGroupBy(.country) // preferred = .country
        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))
        XCTAssertEqual(vm.groupBy, .city)

        vm.clearFilters()
        XCTAssertEqual(vm.groupBy, .country)
        XCTAssertEqual(vm.preferredGroupBy, .country)
    }

    func test_init_hydratesPreferredFromPersistence() async {
        let prefs = InMemoryChartsPreferences()
        prefs.save(
            ChartsPreferenceState(
                period: .thisMonth,
                groupBy: .country,
                preferredGroupBy: .country
            )
        )
        let (vm, _, _, _, _, _) = makeVM(preferences: prefs)
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.groupBy, .country)
        XCTAssertEqual(vm.preferredGroupBy, .country)
    }

    func test_init_legacyBlobWithoutPreferred_fallsBackToGroupBy() async {
        // Old persistence layout — no preferredGroupBy key. The VM
        // must mirror groupBy into preferredGroupBy on load so the
        // first removeFilter call has something sensible to restore.
        let prefs = InMemoryChartsPreferences()
        prefs.save(
            ChartsPreferenceState(
                period: .thisMonth,
                groupBy: .country,
                preferredGroupBy: nil
            )
        )
        let (vm, _, _, _, _, _) = makeVM(preferences: prefs)
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.preferredGroupBy, .country)
    }

    // MARK: - previousStats

    func test_previousStats_computedForThisMonth() async {
        let rApr = record(amount: 5, date: date(2026, 4, 5))
        let rMar = record(amount: 3, date: date(2026, 3, 15))
        let (vm, _, _, _, _, _) = makeVM(records: [rApr, rMar], baseCurrencyCode: "EUR")

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        vm.setMeasure(.cups)

        XCTAssertEqual(vm.stats.recordsInPeriod, 1) // April
        XCTAssertEqual(vm.previousStats?.recordsInPeriod, 1) // March
    }

    func test_previousStats_nilForAllTime() async {
        let r = record(date: date(2026, 4, 5))
        let (vm, _, _, _, _, _) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.allTime)
        XCTAssertNil(vm.previousStats)
    }

    // MARK: - C48 — nextStats / computeStats / pageStats

    func test_nextStats_nilForThisMonth_atNowEdge() async {
        // April records, "now" capped on Apr 30 — `.thisMonth.next`
        // would land in May, which is in the future and therefore
        // domain-suppressed. `nextStats` must therefore be nil.
        let r = record(amount: 5, date: date(2026, 4, 5))
        let (vm, _, _, _, _, _) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        XCTAssertNil(vm.nextStats)
    }

    func test_nextStats_nilForAllTime() async {
        let r = record(date: date(2026, 4, 5))
        let (vm, _, _, _, _, _) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.allTime)
        XCTAssertNil(vm.nextStats)
    }

    func test_nextStats_computedForHistoricMonth() async {
        // Pin period to March (a closed historic month). `next`
        // is April, which exists and has 1 record → nextStats
        // should reflect it.
        let rApr = record(amount: 5, date: date(2026, 4, 5))
        let rMar = record(amount: 3, date: date(2026, 3, 15))
        let (vm, _, _, _, _, _) = makeVM(records: [rApr, rMar])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setMeasure(.cups)
        vm.setPeriod(.custom(start: date(2026, 3, 1), end: date(2026, 3, 31)))

        XCTAssertEqual(vm.stats.recordsInPeriod, 1) // March
        XCTAssertEqual(vm.previousStats?.recordsInPeriod, 0) // Feb
        XCTAssertEqual(vm.nextStats?.recordsInPeriod, 1) // April
    }

    func test_computeStats_forPeriod_matchesActiveStats() async {
        // computeStats(for:) must agree with the VM's own active
        // `stats` when called for the current period. This is the
        // contract the carousel relies on to skip an extra
        // compute pass for the centre page.
        let rA = record(amount: 5, date: date(2026, 4, 5))
        let rB = record(amount: 3, date: date(2026, 3, 15))
        let (vm, _, _, _, _, _) = makeVM(records: [rA, rB])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        vm.setMeasure(.cups)

        let recomputed = vm.computeStats(for: vm.period)
        XCTAssertEqual(recomputed, vm.stats)
    }

    func test_pageStats_forNeighbourReturnsStatsAndPreviousStats() async {
        // For an arbitrary historic page (March), pageStats must
        // expose both the page's own stats and its `previous`
        // (Feb) so the hero card on the neighbour can render its
        // delta tag without the carousel doing extra plumbing.
        let rMar = record(amount: 3, date: date(2026, 3, 15))
        let rFeb = record(amount: 7, date: date(2026, 2, 10))
        let (vm, _, _, _, _, _) = makeVM(records: [rMar, rFeb])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setMeasure(.cups)

        let pair = vm.pageStats(for: .custom(
            start: date(2026, 3, 1),
            end: date(2026, 3, 31)
        ))
        XCTAssertEqual(pair.stats.recordsInPeriod, 1)         // March
        XCTAssertEqual(pair.previousStats?.recordsInPeriod, 1) // Feb
    }

    // MARK: - FX snapshot

    func test_fxSnapshot_hydratedOnStart() async {
        let (vm, _, _, _, _, _) = makeVM()

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.fxSnapshot != nil }

        XCTAssertNotNil(vm.fxSnapshot)
    }

    func test_fxSnapshot_initialFailureSilent() async {
        let prefs = InMemoryChartsPreferences()
        let repo = RecordRepositoryMock(seed: [], clock: { Self.now })
        let fx = FXServiceMock()
        fx.stubbedError = .offline
        let sizes = InMemoryUserDrinkSizeRepository()
        let vm = ChartsViewModel(
            userID: "u1",
            registeredAt: Self.registeredAt,
            recordRepository: repo,
            userDrinkSizeRepository: sizes,
            fxService: fx,
            appCatalogs: .preview,
            preferences: prefs,
            baseCurrencyCode: "EUR",
            clock: { Self.now },
            calendar: Self.calendar
        )

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertNil(vm.fxSnapshot)
        XCTAssertNil(vm.topLevelError)
    }

    func test_refreshFXSnapshot_onOfflineFailureSetsError() async {
        let (vm, _, fx, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.fxSnapshot != nil }

        fx.stubbedError = .offline
        await vm.refreshFXSnapshot()

        XCTAssertEqual(vm.topLevelError, .fxOffline)
    }

    func test_dismissTopLevelError_clearsBanner() async {
        let (vm, _, fx, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.fxSnapshot != nil }

        fx.stubbedError = .offline
        await vm.refreshFXSnapshot()
        XCTAssertNotNil(vm.topLevelError)

        vm.dismissTopLevelError()
        XCTAssertNil(vm.topLevelError)
    }

    // MARK: - Live emissions

    func test_liveRecordCreate_recomputesStats() async {
        let (vm, repo, _, _, _, _) = makeVM()

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.stats.recordsInPeriod, 0)

        let r = record(date: date(2026, 4, 20))
        _ = try? await repo.create(r)

        await waitUntil { vm.stats.recordsInPeriod == 1 }
    }

    func test_liveCustomDrinkSize_recomputesLiters() async {
        let customSize = UserDrinkSize(id: UUID(), volumeML: 444, createdAt: Self.now)
        let r = record(drinkSizeID: customSize.id.uuidString, date: date(2026, 4, 15))
        let (vm, _, _, sizes, _, _) = makeVM(records: [r], customSizes: [customSize])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setMeasure(.liters)
        await waitUntil { vm.stats.totalValue > 0 }
        let beforeTotal = vm.stats.totalValue

        // Add another custom size — shouldn't change the total because
        // the existing record's drinkSizeID is fixed.
        let extra = UserDrinkSize(id: UUID(), volumeML: 999, createdAt: Self.now)
        _ = try? await sizes.add(extra, userID: "u1")

        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(vm.stats.totalValue, beforeTotal)
    }

    // MARK: - Idempotent start

    func test_start_idempotent() async {
        let r = record(date: date(2026, 4, 15))
        let (vm, _, _, _, _, _) = makeVM(records: [r])

        let task1 = Task { await vm.start() }
        let task2 = Task { await vm.start() }
        defer { task1.cancel(); task2.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.records.count, 1)
    }

    // MARK: - View helpers (canGoPrev/Next, periodChipPresentation)

    func test_canGoPrev_disabledWhenAtRegistrationFloor() async {
        // Registered very recently — previous month would be before
        // registration → disabled.
        let recent = Self.now.addingTimeInterval(-86_400 * 5)
        let prefs = InMemoryChartsPreferences(initial: ChartsPreferenceState(period: .thisMonth))
        let repo = RecordRepositoryMock(seed: [], clock: { Self.now })
        let fx = FXServiceMock(snapshots: ["2026-04-30": .fixture()])
        let vm = ChartsViewModel(
            userID: "u1",
            registeredAt: recent,
            recordRepository: repo,
            userDrinkSizeRepository: InMemoryUserDrinkSizeRepository(),
            fxService: fx,
            appCatalogs: .preview,
            preferences: prefs,
            baseCurrencyCode: "EUR",
            clock: { Self.now },
            calendar: Self.calendar
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertFalse(vm.canGoToPreviousPeriod)
    }

    func test_recordEarlierOnRegistrationDay_isCounted() async {
        // Signed up at 11:00; a cup logged at 09:00 the same day (guest
        // session, Calendar prefill) used to be cut by the exact-moment floor.
        let registeredAt = date(2026, 4, 30, hour: 11)
        let morning = record(date: date(2026, 4, 30, hour: 9))
        let prefs = InMemoryChartsPreferences(initial: ChartsPreferenceState(period: .thisMonth))
        let vm = ChartsViewModel(
            userID: "u1",
            registeredAt: registeredAt,
            recordRepository: RecordRepositoryMock(seed: [morning], clock: { Self.now }),
            userDrinkSizeRepository: InMemoryUserDrinkSizeRepository(),
            fxService: FXServiceMock(snapshots: ["2026-04-30": .fixture()]),
            appCatalogs: .preview,
            preferences: prefs,
            baseCurrencyCode: "EUR",
            clock: { Self.now },
            calendar: Self.calendar
        )
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        XCTAssertEqual(vm.registeredAt, date(2026, 4, 30, hour: 0))
        XCTAssertEqual(vm.records.map(\.id), [morning.id])
    }

    func test_canGoNext_disabledForThisMonth() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        XCTAssertFalse(vm.canGoToNextPeriod)
    }

    func test_canGoPrevNext_falseForAllTime() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.allTime)
        XCTAssertFalse(vm.canGoToPreviousPeriod)
        XCTAssertFalse(vm.canGoToNextPeriod)
    }

    func test_canGoPrev_trueForRollableHistoricMonth() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        XCTAssertTrue(vm.canGoToPreviousPeriod)

        vm.goToPreviousPeriod()
        // Now sitting on March 2026 — prev (Feb 2026) and next (Apr,
        // capped at "now" → still prev period for the live view) both
        // accessible.
        XCTAssertTrue(vm.canGoToPreviousPeriod)
        XCTAssertTrue(vm.canGoToNextPeriod)
    }

    func test_periodChipPresentation_thisMonth_returnsLocalizedKey() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        if case .localizedKey(let key) = vm.periodChipPresentation {
            XCTAssertEqual(key, "charts.period.thisMonth")
        } else {
            XCTFail("Expected .localizedKey for .thisMonth")
        }
    }

    func test_periodChipPresentation_customRange_returnsLiteral() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let start = date(2026, 4, 1)
        let end = date(2026, 4, 5)
        vm.setPeriod(.custom(start: start, end: end))

        if case .literal(let value) = vm.periodChipPresentation {
            XCTAssertFalse(value.isEmpty)
        } else {
            XCTFail("Expected .literal for custom range")
        }
    }

    // MARK: - Custom drink types

    func test_customDrinkTypes_observed_onStart() async {
        let custom = UserDrinkType(id: UUID(), name: "My Drink", emoji: "☕", createdAt: Self.now)
        let (vm, _, _, _, _, _) = makeVM(customTypes: [custom])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.customDrinkTypes.isEmpty }

        XCTAssertEqual(vm.customDrinkTypes.first?.id, custom.id)
    }

    // MARK: - Filter display resolver

    func test_filterDisplayResolver_systemDrinkType_renders() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let display = vm.filterDisplayResolver.display(
            ChartsFilter(kind: .drinkType, value: "americano")
        )
        XCTAssertNil(display.leading)
        XCTAssertFalse(display.title.isEmpty)
    }

    func test_filterDisplayResolver_customDrinkType_rendersEmojiAndName() async {
        let custom = UserDrinkType(id: UUID(), name: "Special Brew", emoji: "🌱", createdAt: Self.now)
        let (vm, _, _, _, _, _) = makeVM(customTypes: [custom])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.customDrinkTypes.isEmpty }

        let display = vm.filterDisplayResolver.display(
            ChartsFilter(kind: .drinkType, value: custom.id.uuidString)
        )
        XCTAssertEqual(display.leading, "🌱")
        XCTAssertEqual(display.title, "Special Brew")
    }

    func test_filterDisplayResolver_country_rendersFlagEmoji() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let display = vm.filterDisplayResolver.display(
            ChartsFilter(kind: .country, value: "US")
        )
        // Flag emoji is two regional-indicator symbols → 2 unicode
        // scalars but 1 grapheme cluster.
        XCTAssertNotNil(display.leading)
        XCTAssertEqual(display.leading?.unicodeScalars.count, 2)
    }

    func test_filterDisplayResolver_city_rendersValueAsTitle() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let display = vm.filterDisplayResolver.display(
            ChartsFilter(kind: .city, value: "Boston")
        )
        XCTAssertNil(display.leading)
        XCTAssertEqual(display.title, "Boston")
    }

    func test_filterDisplayResolver_unknownDrinkType_showsUnknownDrink() async {
        let (vm, _, _, _, _, _) = makeVM()
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let display = vm.filterDisplayResolver.display(
            ChartsFilter(kind: .drinkType, value: "zzz-orphan-id")
        )
        XCTAssertEqual(display.title, "Unknown drink")
    }

    // MARK: - C49 — recordsForSheet / deleteRecord

    /// Without a selection, `recordsForSheet` must equal the live
    /// `stats.recordsInPeriod`. This is the badge ↔ sheet
    /// invariant the user sees: tap "6 записей" → see 6 rows.
    func test_recordsForSheet_countMatchesStatsBadge_noSelection() async {
        let inside = [
            record(date: date(2026, 4, 5)),
            record(date: date(2026, 4, 10)),
            record(date: date(2026, 4, 20))
        ]
        let outside = record(date: date(2026, 3, 5)) // March — out of thisMonth
        let (vm, _, _, _, _, _) = makeVM(records: inside + [outside])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        let rows = vm.recordsForSheet(selectedItemID: nil)
        XCTAssertEqual(rows.count, vm.stats.recordsInPeriod)
        XCTAssertEqual(rows.count, 3)
    }

    /// With a sector-row selected, the sheet's row count must equal
    /// the bucket's `recordCount` (the badge in selection mode reads
    /// `selectedItem.recordCount`). Otherwise the badge says "2"
    /// and the sheet would show all 3 — exactly the user-confusion
    /// scenario the helper is meant to prevent.
    func test_recordsForSheet_countMatchesSelectedBucketCount() async {
        let espressoA = record(drinkTypeID: "espresso", date: date(2026, 4, 5))
        let espressoB = record(drinkTypeID: "espresso", date: date(2026, 4, 6))
        let americano = record(drinkTypeID: "americano", date: date(2026, 4, 7))
        let (vm, _, _, _, _, _) = makeVM(records: [espressoA, espressoB, americano])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        vm.setMeasure(.cups)

        // The espresso item id == "espresso" (drinkType bucketKey).
        let espressoItem = vm.stats.items.first { $0.id == "espresso" }
        XCTAssertNotNil(espressoItem)
        XCTAssertEqual(espressoItem?.recordCount, 2)

        let rows = vm.recordsForSheet(selectedItemID: "espresso")
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(Set(rows.map(\.id)), Set([espressoA.id, espressoB.id]))
    }

    /// Active chip filters must propagate into the sheet — same
    /// invariant: badge count and sheet count are always equal.
    func test_recordsForSheet_chipFilterPropagation() async {
        let usEspresso = record(drinkTypeID: "espresso", date: date(2026, 4, 5), country: "US")
        let ruEspresso = record(drinkTypeID: "espresso", date: date(2026, 4, 6), country: "RU")
        let (vm, _, _, _, _, _) = makeVM(records: [usEspresso, ruEspresso])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))

        let rows = vm.recordsForSheet(selectedItemID: nil)
        XCTAssertEqual(rows.count, vm.stats.recordsInPeriod)
        XCTAssertEqual(rows.map(\.id), [usEspresso.id])
    }

    /// Sheet sorts newest-first regardless of input order. Mirrors
    /// the pure `ChartsRecordsQuery` test — repeated here because
    /// any future regression that re-sorts inside the VM would
    /// break the user-visible ordering without breaking the pure
    /// helper test.
    func test_recordsForSheet_newestFirst() async {
        let early = record(date: date(2026, 4, 1))
        let mid = record(date: date(2026, 4, 15))
        let late = record(date: date(2026, 4, 25))
        let (vm, _, _, _, _, _) = makeVM(records: [early, mid, late])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        let rows = vm.recordsForSheet(selectedItemID: nil)
        XCTAssertEqual(rows.map(\.id), [late.id, mid.id, early.id])
    }

    /// Selection on the "Unknown" bucket (a sector for records
    /// missing the grouping field) must keep only those records.
    /// Realistic case: country-axis bucket for records whose
    /// `place.countryCode == nil`.
    func test_recordsForSheet_unknownBucketSelection() async {
        let us = record(date: date(2026, 4, 5), country: "US")
        let unknown = record(date: date(2026, 4, 6), country: nil)
        let (vm, _, _, _, _, _) = makeVM(records: [us, unknown])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.setPeriod(.thisMonth)
        _ = vm.setGroupBy(.country)

        // The Unknown bucket id is `ChartsGroupItem.unknownID`.
        let rows = vm.recordsForSheet(selectedItemID: ChartsGroupItem.unknownID)
        XCTAssertEqual(rows.map(\.id), [unknown.id])
    }

    // MARK: - C51d — pdfReport wiring

    /// `pdfReport(...)` must hand `ChartsPDFReport.build(...)` the
    /// same record set that `recordsForSheet(...)` would return.
    /// Otherwise the badge count, the sheet rows, and the PDF
    /// records section drift apart — exactly the data-mismatch
    /// the share path is supposed to prevent.
    func test_pdfReport_recordsMatchSheetWithoutSelection() async {
        let inside = [
            record(date: date(2026, 4, 5)),
            record(date: date(2026, 4, 10)),
            record(date: date(2026, 4, 20))
        ]
        let outside = record(date: date(2026, 3, 5))
        let (vm, _, _, _, _, _) = makeVM(records: inside + [outside])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        vm.setPeriod(.thisMonth)

        let report = vm.pdfReport(
            selectedItemID: nil,
            locale: Locale(identifier: "en_US"),
            documentTitle: "Coffee Report"
        )
        let sheetRows = vm.recordsForSheet(selectedItemID: nil)
        XCTAssertEqual(report.records.count, sheetRows.count)
        XCTAssertEqual(report.records.count, 3)
    }

    /// With a sector selected, the PDF must narrow to the same
    /// bucket the sheet shows. Identical invariant to
    /// `recordsForSheet`'s selected-bucket test, but applied to
    /// the PDF builder.
    func test_pdfReport_recordsRespectSelection() async {
        let espressoA = record(drinkTypeID: "espresso", date: date(2026, 4, 5))
        let espressoB = record(drinkTypeID: "espresso", date: date(2026, 4, 6))
        let americano = record(drinkTypeID: "americano", date: date(2026, 4, 7))
        let (vm, _, _, _, _, _) = makeVM(records: [espressoA, espressoB, americano])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        vm.setPeriod(.thisMonth)
        vm.setMeasure(.cups)

        let report = vm.pdfReport(
            selectedItemID: "espresso",
            locale: Locale(identifier: "en_US"),
            documentTitle: "Coffee Report"
        )
        XCTAssertEqual(report.records.count, 2)
    }

    /// Active filter chips must surface as `activeFilterTexts` so
    /// the cover page recap reads the same as the on-screen chip
    /// strip (and the records sheet's recap header).
    func test_pdfReport_activeFiltersFlowToCover() async {
        let usEspresso = record(drinkTypeID: "espresso", date: date(2026, 4, 5), country: "US")
        let ruEspresso = record(drinkTypeID: "espresso", date: date(2026, 4, 6), country: "RU")
        let (vm, _, _, _, _, _) = makeVM(records: [usEspresso, ruEspresso])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        vm.setPeriod(.thisMonth)
        vm.applyFilter(ChartsFilter(kind: .country, value: "US"))

        let report = vm.pdfReport(
            selectedItemID: nil,
            locale: Locale(identifier: "en_US"),
            documentTitle: "Coffee Report"
        )
        XCTAssertEqual(report.activeFilterTexts.count, 1)
        // Resolver prepends the flag emoji as `display.leading`.
        // We check substring rather than exact equality to keep the
        // test resilient to flag-rendering tweaks.
        XCTAssertTrue(
            report.activeFilterTexts.first?.contains("United States") == true,
            "expected US filter to surface; got \(report.activeFilterTexts)"
        )
    }

    /// `documentTitle` should pass straight through — the VM is
    /// not allowed to override what the call-site supplies.
    func test_pdfReport_documentTitlePassesThrough() async {
        let (vm, _, _, _, _, _) = makeVM(records: [record(date: date(2026, 4, 5))])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        vm.setPeriod(.thisMonth)

        let report = vm.pdfReport(
            selectedItemID: nil,
            locale: Locale(identifier: "en_US"),
            documentTitle: "My Custom Title"
        )
        XCTAssertEqual(report.documentTitle, "My Custom Title")
    }

    /// `deleteRecord` removes the row from the live snapshot. The
    /// `observeAll()` stream re-emits, `recompute()` fires, and
    /// the next `recordsForSheet` call returns the smaller set.
    func test_deleteRecord_removesFromLiveSnapshot() async {
        let r1 = record(date: date(2026, 4, 5))
        let r2 = record(date: date(2026, 4, 6))
        let (vm, _, _, _, _, _) = makeVM(records: [r1, r2])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.recordsForSheet(selectedItemID: nil).count, 2)

        await vm.deleteRecord(r1)
        // Wait for the observeAll() emission to land.
        await waitUntil { vm.recordsForSheet(selectedItemID: nil).count == 1 }
        XCTAssertEqual(vm.recordsForSheet(selectedItemID: nil).first?.id, r2.id)
    }
}

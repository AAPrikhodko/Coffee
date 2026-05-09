import XCTest
@testable import Coffee

@MainActor
final class CalendarTabViewModelTests: XCTestCase {

    // MARK: - Reference dates

    /// 2026-05-12T12:00:00Z. Aligns with Phase 5 fixtures so the
    /// tab opens "in May" by default.
    private static let now = Date(timeIntervalSince1970: 1_778_587_200)
    /// 2025-09-15 — about 8 months before "now". Gives us several
    /// reachable months for navigation tests without making the
    /// fixture span unrealistic.
    private static let registeredAt = Date(timeIntervalSince1970: 1_757_894_400)

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1
        return cal
    }()

    // MARK: - Builders

    private func makeVM(
        records: [Record] = [],
        registeredAt: Date = registeredAt,
        now: Date = now
    ) -> (vm: CalendarTabViewModel, repo: RecordRepositoryMock) {
        let repo = RecordRepositoryMock(seed: records, clock: { now })
        let vm = CalendarTabViewModel(
            userID: "u1",
            registeredAt: registeredAt,
            recordRepository: repo,
            clock: { now },
            calendar: Self.calendar
        )
        return (vm, repo)
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d; comps.hour = hour
        return Self.calendar.date(from: comps)!
    }

    private func record(
        drinkTypeID: String = "americano",
        drinkSizeID: String = "ml250",
        amount: Decimal = 4,
        currency: String = "USD",
        date: Date
    ) -> Record {
        Record.fixture(
            drinkTypeID: drinkTypeID,
            drinkSizeID: drinkSizeID,
            price: Money(amount: amount, currencyCode: currency),
            date: date
        )
    }

    /// Polls `predicate` (10 ms ticks) up to `timeout`, mirroring
    /// `ChartsViewModelTests.waitUntil`. Live stream emissions can
    /// arrive a tick late; this is the cheapest way to wait for
    /// them without imposing artificial delays everywhere.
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

    private func startOfMonth(_ d: Date) -> Date {
        Self.calendar.dateInterval(of: .month, for: d)!.start
    }

    // MARK: - Init

    func test_init_displaysCurrentMonth() {
        let (vm, _) = makeVM()
        XCTAssertEqual(vm.displayedMonth, startOfMonth(Self.now))
    }

    func test_init_selectsTodayByDefault() {
        let (vm, _) = makeVM()
        let today = Self.calendar.startOfDay(for: Self.now)
        XCTAssertEqual(vm.selectedDay, today)
    }

    func test_init_isLoadingTrueBeforeFirstSnapshot() {
        let (vm, _) = makeVM()
        XCTAssertTrue(vm.isLoading)
        XCTAssertTrue(vm.records.isEmpty)
    }

    // MARK: - Start / live stream

    func test_start_loadsRecordsFromObserveStream() async {
        let r = record(date: date(2026, 5, 1))
        let (vm, _) = makeVM(records: [r])

        let task = Task { await vm.start() }
        defer { task.cancel() }

        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.records.count, 1)
    }

    func test_start_isIdempotent() async {
        let r = record(date: date(2026, 5, 1))
        let (vm, _) = makeVM(records: [r])

        let task1 = Task { await vm.start() }
        defer { task1.cancel() }
        await waitUntil { vm.isLoading == false }

        // Second call should return immediately without restarting
        // the observer. We can't directly assert "no observer
        // started" without exposing internals, but at minimum the
        // state stays consistent and the call doesn't hang / crash.
        let task2 = Task { await vm.start() }
        task2.cancel()
        XCTAssertEqual(vm.records.count, 1)
    }

    func test_liveSnapshot_updatesRecordsAfterCreate() async {
        let (vm, repo) = makeVM(records: [])
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.records.count, 0)

        _ = try? await repo.create(record(date: date(2026, 5, 8)))
        await waitUntil { vm.records.count == 1 }
    }

    // MARK: - Navigation bounds

    func test_canGoToPreviousMonth_trueAboveRegistrationMonth() {
        let (vm, _) = makeVM()
        XCTAssertTrue(vm.canGoToPreviousMonth)
    }

    func test_canGoToPreviousMonth_falseAtRegistrationMonth() {
        // Pin `registeredAt` to the same month as `now`.
        let (vm, _) = makeVM(registeredAt: Self.now)
        XCTAssertFalse(vm.canGoToPreviousMonth)
    }

    func test_canGoToNextMonth_falseAtCurrentMonth() {
        let (vm, _) = makeVM()
        XCTAssertFalse(vm.canGoToNextMonth)
    }

    func test_canGoToNextMonth_trueAfterPanningBack() {
        let (vm, _) = makeVM()
        vm.goToPreviousMonth()
        XCTAssertTrue(vm.canGoToNextMonth)
    }

    // MARK: - Navigation behaviour

    func test_goToPreviousMonth_decrementsAndClearsSelection() {
        let (vm, _) = makeVM()
        XCTAssertNotNil(vm.selectedDay)

        vm.goToPreviousMonth()
        let expected = startOfMonth(date(2026, 4, 1))
        XCTAssertEqual(vm.displayedMonth, expected)
        XCTAssertNil(vm.selectedDay)
    }

    func test_goToPreviousMonth_noOpAtRegistrationMonth() {
        let (vm, _) = makeVM(registeredAt: Self.now)
        let before = vm.displayedMonth
        vm.goToPreviousMonth()
        XCTAssertEqual(vm.displayedMonth, before)
    }

    func test_goToNextMonth_incrementsAndClearsSelection() {
        let (vm, _) = makeVM()
        // Pan back first so `next` is enabled.
        vm.goToPreviousMonth()
        let beforeSelection = vm.selectedDay  // already nil after previous
        XCTAssertNil(beforeSelection)
        // Re-select something to assert it gets cleared.
        vm.selectDay(date(2026, 4, 10))
        XCTAssertNotNil(vm.selectedDay)

        vm.goToNextMonth()
        XCTAssertEqual(vm.displayedMonth, startOfMonth(Self.now))
        XCTAssertNil(vm.selectedDay)
    }

    func test_goToNextMonth_noOpAtCurrentMonth() {
        let (vm, _) = makeVM()
        let before = vm.displayedMonth
        vm.goToNextMonth()
        XCTAssertEqual(vm.displayedMonth, before)
    }

    // MARK: - goToToday (C55 polish v4)

    /// Default state: VM opens on now-month with today already
    /// selected → no work for the Today button to do.
    func test_canGoToToday_falseOnInitialDefault() {
        let (vm, _) = makeVM()
        XCTAssertFalse(vm.canGoToToday)
    }

    /// User panned away from now-month → Today is the obvious
    /// shortcut back, button should enable.
    func test_canGoToToday_trueAfterPanningBack() {
        let (vm, _) = makeVM()
        vm.goToPreviousMonth()
        XCTAssertTrue(vm.canGoToToday)
    }

    /// Same month, but the user toggled the today selection off →
    /// Today is still actionable (re-selecting today is a state
    /// change).
    func test_canGoToToday_trueWhenTodayDeselectedSameMonth() {
        let (vm, _) = makeVM()
        vm.selectDay(nil)
        XCTAssertTrue(vm.canGoToToday)
    }

    /// `goToToday` is **not** a toggle. Calling it from the
    /// already-on-today state is a no-op shape (today stays
    /// selected), which is the opposite of `selectDay(today)`.
    func test_goToToday_doesNotToggleSelectionAway() {
        let (vm, _) = makeVM()
        // Defensive: today is selected by default.
        XCTAssertNotNil(vm.selectedDay)
        vm.goToToday()
        XCTAssertNotNil(vm.selectedDay, "today must remain selected")
        XCTAssertTrue(Self.calendar.isDate(vm.selectedDay!, inSameDayAs: Self.now))
    }

    /// From any other month + any selection (or none),
    /// `goToToday()` lands on (now-month, today) regardless.
    func test_goToToday_snapsBothMonthAndSelection() {
        let (vm, _) = makeVM()
        vm.goToPreviousMonth()      // away from now-month
        vm.selectDay(date(2026, 4, 5))  // arbitrary other-day selection
        vm.goToToday()
        XCTAssertEqual(vm.displayedMonth, startOfMonth(Self.now))
        XCTAssertNotNil(vm.selectedDay)
        XCTAssertTrue(Self.calendar.isDate(vm.selectedDay!, inSameDayAs: Self.now))
    }

    // MARK: - jumpTo

    func test_jumpTo_normalisesToMonthStart() {
        let (vm, _) = makeVM()
        vm.jumpTo(month: date(2026, 3, 17, hour: 9))
        XCTAssertEqual(vm.displayedMonth, startOfMonth(date(2026, 3, 1)))
    }

    func test_jumpTo_clampsToRegistrationMonth() {
        let (vm, _) = makeVM()
        // Try to jump way before registration (Sep 2025).
        vm.jumpTo(month: date(2024, 1, 1))
        XCTAssertEqual(vm.displayedMonth, startOfMonth(Self.registeredAt))
    }

    func test_jumpTo_clampsToCurrentMonth() {
        let (vm, _) = makeVM()
        // Try to jump into the future.
        vm.jumpTo(month: date(2027, 1, 1))
        XCTAssertEqual(vm.displayedMonth, startOfMonth(Self.now))
    }

    func test_jumpTo_clearsSelection() {
        let (vm, _) = makeVM()
        XCTAssertNotNil(vm.selectedDay)
        vm.jumpTo(month: date(2026, 3, 1))
        XCTAssertNil(vm.selectedDay)
    }

    func test_jumpTo_sameMonth_keepsSelection() {
        let (vm, _) = makeVM()
        let before = vm.selectedDay
        vm.jumpTo(month: Self.now)
        // No-op: same month, selection stays untouched.
        XCTAssertEqual(vm.selectedDay, before)
    }

    // MARK: - Selection

    func test_selectDay_setsSelectionAtDayStart() {
        let (vm, _) = makeVM()
        let target = date(2026, 5, 3, hour: 14)
        vm.selectDay(target)
        XCTAssertEqual(vm.selectedDay, Self.calendar.startOfDay(for: target))
    }

    func test_selectDay_sameDayTwice_togglesToNil() {
        let (vm, _) = makeVM()
        let target = date(2026, 5, 3)
        vm.selectDay(target)
        vm.selectDay(target)
        XCTAssertNil(vm.selectedDay)
    }

    func test_selectDay_differentDay_replacesSelection() {
        let (vm, _) = makeVM()
        vm.selectDay(date(2026, 5, 3))
        vm.selectDay(date(2026, 5, 4))
        XCTAssertEqual(vm.selectedDay, Self.calendar.startOfDay(for: date(2026, 5, 4)))
    }

    func test_selectDay_nilExplicitly_clearsSelection() {
        let (vm, _) = makeVM()
        vm.selectDay(date(2026, 5, 3))
        vm.selectDay(nil)
        XCTAssertNil(vm.selectedDay)
    }

    // MARK: - Derived data

    func test_daysData_followsDisplayedMonth() async {
        let r1 = record(date: date(2026, 5, 1))
        let r2 = record(date: date(2026, 5, 2))
        let r3 = record(date: date(2026, 4, 28))
        let (vm, _) = makeVM(records: [r1, r2, r3])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        // May → only May records visible.
        XCTAssertEqual(vm.daysData.count, 2)

        vm.goToPreviousMonth()
        // April → only April record visible.
        XCTAssertEqual(vm.daysData.count, 1)
    }

    func test_recordsForSelectedDay_returnsEmptyWhenNoSelection() {
        let (vm, _) = makeVM()
        vm.selectDay(nil)
        XCTAssertTrue(vm.recordsForSelectedDay().isEmpty)
    }

    func test_recordsForSelectedDay_filtersToSelectedDay() async {
        let inDay = record(date: date(2026, 5, 8, hour: 9))
        let alsoInDay = record(date: date(2026, 5, 8, hour: 17))
        let outsideDay = record(date: date(2026, 5, 7))
        let (vm, _) = makeVM(records: [inDay, alsoInDay, outsideDay])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.selectDay(date(2026, 5, 8))
        let result = vm.recordsForSelectedDay()
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.allSatisfy { Self.calendar.isDate($0.date, inSameDayAs: date(2026, 5, 8)) })
    }

    func test_recordsForSelectedDay_sortedNewestFirst() async {
        let earliest = record(date: date(2026, 5, 8, hour: 8))
        let middle = record(date: date(2026, 5, 8, hour: 12))
        let latest = record(date: date(2026, 5, 8, hour: 20))
        let (vm, _) = makeVM(records: [earliest, latest, middle])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        vm.selectDay(date(2026, 5, 8))
        let dates = vm.recordsForSelectedDay().map(\.date)
        XCTAssertEqual(dates, [latest.date, middle.date, earliest.date])
    }

    func test_recordsForSelectedDay_excludesFutureRecords() async {
        // Defensive guard: a dirty repo emits a future-dated row;
        // it must not appear under any selection. `now` here is
        // 2026-05-12T12:00, so the 5-13 record is fully in the
        // future and must be filtered out even when the user
        // explicitly picks that day.
        let pastDay = record(date: date(2026, 5, 11, hour: 9))
        let futureDay = record(date: date(2026, 5, 13, hour: 9))
        let (vm, _) = makeVM(records: [pastDay, futureDay])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        // Explicit clear first so the initial today-selection
        // doesn't toggle off when we pick today below.
        vm.selectDay(nil)

        vm.selectDay(date(2026, 5, 11))
        let pastResult = vm.recordsForSelectedDay()
        XCTAssertEqual(pastResult.count, 1)
        XCTAssertEqual(pastResult.first?.id, pastDay.id)

        vm.selectDay(date(2026, 5, 13))
        XCTAssertTrue(
            vm.recordsForSelectedDay().isEmpty,
            "future-dated records must be filtered out of the day list"
        )
    }

    func test_recordsForSelectedDay_initialTodaySelection_returnsTodayRecords() async {
        // Documents the initial-state contract: VM opens with today
        // selected, so the day list reflects today's records on
        // the very first frame without an explicit selectDay call.
        let earlier = record(date: date(2026, 5, 12, hour: 8))
        let other = record(date: date(2026, 5, 11, hour: 12))
        let (vm, _) = makeVM(records: [earlier, other])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }

        let result = vm.recordsForSelectedDay()
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.id, earlier.id)
    }

    // MARK: - Mutations

    func test_deleteRecord_removesFromLiveSnapshot() async {
        let r1 = record(date: date(2026, 5, 8))
        let r2 = record(date: date(2026, 5, 8))
        let (vm, _) = makeVM(records: [r1, r2])

        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false }
        XCTAssertEqual(vm.records.count, 2)

        await vm.deleteRecord(r1)
        await waitUntil { vm.records.count == 1 }
        XCTAssertEqual(vm.records.first?.id, r2.id)
    }

    // MARK: - CalendarError mapping

    func test_calendarError_mapsRepositoryErrors() {
        XCTAssertEqual(
            CalendarError(repositoryError: .offline),
            .offline
        )
        XCTAssertEqual(
            CalendarError(repositoryError: .permissionDenied),
            .permissionDenied
        )
        if case .underlying = CalendarError(repositoryError: .notFound) {
            // Expected — `.notFound` collapses to `.underlying` since
            // delete-twice is treated as a benign no-op message.
        } else {
            XCTFail("notFound should map to .underlying")
        }
    }

    func test_dismissTopLevelError_clearsError() async {
        let (vm, _) = makeVM()
        // Synthetically inject by calling deleteRecord on a record
        // whose id isn't in the repo — RecordRepositoryMock's
        // delete is idempotent (no-op on missing ids), so we can't
        // produce a real error this way. Instead, verify dismiss
        // is a safe no-op when error is already nil, then re-test
        // it once a real failure path lands (Firestore impl).
        XCTAssertNil(vm.topLevelError)
        vm.dismissTopLevelError()
        XCTAssertNil(vm.topLevelError)
    }
}

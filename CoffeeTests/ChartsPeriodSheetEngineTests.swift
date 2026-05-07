import XCTest
@testable import Coffee

final class ChartsPeriodSheetEngineTests: XCTestCase {

    // MARK: - Reference dates

    /// 2026-04-30T12:00:00Z, Thursday — same anchor as ChartsPeriodTests.
    private static let now = Date(timeIntervalSince1970: 1_777_550_400)
    private static let registeredAt = Date(timeIntervalSince1970: 1_577_836_800) // 2020-01-01

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1 // Sunday
        return cal
    }()

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = hour
        return Self.calendar.date(from: comps)!
    }

    // MARK: - allPresets

    func test_allPresets_listsExactlyTheFourSemanticPresets() {
        XCTAssertEqual(
            ChartsPeriod.allPresets,
            [.thisWeek, .thisMonth, .thisYear, .allTime]
        )
    }

    func test_isPreset_trueForSemantic_falseForCustom() {
        XCTAssertTrue(ChartsPeriod.thisWeek.isPreset)
        XCTAssertTrue(ChartsPeriod.thisMonth.isPreset)
        XCTAssertTrue(ChartsPeriod.thisYear.isPreset)
        XCTAssertTrue(ChartsPeriod.allTime.isPreset)
        XCTAssertFalse(ChartsPeriod.custom(start: Self.now, end: Self.now).isPreset)
    }

    // MARK: - initialDraftRange

    func test_initialDraftRange_thisMonth_resolvesViaInterval() {
        let (start, end) = ChartsPeriodSheetEngine.initialDraftRange(
            for: .thisMonth,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(start, makeDate(2026, 4, 1, hour: 0))
        XCTAssertEqual(end, Self.now)
    }

    func test_initialDraftRange_allTime_floorsAtRegisteredAt() {
        let (start, end) = ChartsPeriodSheetEngine.initialDraftRange(
            for: .allTime,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(start, Self.registeredAt)
        XCTAssertEqual(end, Self.now)
    }

    func test_initialDraftRange_custom_returnsRawDates() {
        // Even out-of-bounds — sheet seeds with what the user typed.
        let raw = ChartsPeriod.custom(
            start: makeDate(2025, 1, 15),
            end: makeDate(2025, 6, 15)
        )
        let (start, end) = ChartsPeriodSheetEngine.initialDraftRange(
            for: raw,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(start, makeDate(2025, 1, 15))
        XCTAssertEqual(end, makeDate(2025, 6, 15))
    }

    func test_initialDraftRange_custom_invertedRange_isOrdered() {
        // Defensive: a buggy older build might have stored start > end.
        let inverted = ChartsPeriod.custom(
            start: makeDate(2025, 6, 15),
            end: makeDate(2025, 1, 15)
        )
        let (start, end) = ChartsPeriodSheetEngine.initialDraftRange(
            for: inverted,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertEqual(start, makeDate(2025, 1, 15))
        XCTAssertEqual(end, makeDate(2025, 6, 15))
    }

    // MARK: - makeCustomPeriod

    func test_makeCustomPeriod_withinBounds_returnsAsIs() {
        let result = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: makeDate(2025, 3, 1),
            end: makeDate(2025, 3, 15),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        guard case .custom(let s, let e) = result else { return XCTFail("expected .custom") }
        XCTAssertEqual(s, makeDate(2025, 3, 1))
        XCTAssertEqual(e, makeDate(2025, 3, 15))
    }

    func test_makeCustomPeriod_swapsInvertedInput() {
        let result = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: makeDate(2025, 3, 15),
            end: makeDate(2025, 3, 1),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        guard case .custom(let s, let e) = result else { return XCTFail("expected .custom") }
        XCTAssertEqual(s, makeDate(2025, 3, 1))
        XCTAssertEqual(e, makeDate(2025, 3, 15))
    }

    func test_makeCustomPeriod_floorsStartAtRegisteredAt() {
        let result = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: makeDate(2018, 1, 1), // pre-registration
            end: makeDate(2025, 3, 15),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        guard case .custom(let s, let e) = result else { return XCTFail("expected .custom") }
        XCTAssertEqual(s, Self.registeredAt)
        XCTAssertEqual(e, makeDate(2025, 3, 15))
    }

    func test_makeCustomPeriod_capsEndAtNow() {
        let result = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: makeDate(2025, 3, 1),
            end: makeDate(2030, 1, 1), // future
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        guard case .custom(let s, let e) = result else { return XCTFail("expected .custom") }
        XCTAssertEqual(s, makeDate(2025, 3, 1))
        XCTAssertEqual(e, Self.now)
    }

    func test_makeCustomPeriod_fullyPostNow_collapsesToSingleInstantAtNow() {
        let result = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: makeDate(2030, 5, 1),
            end: makeDate(2030, 6, 1),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        guard case .custom(let s, let e) = result else { return XCTFail("expected .custom") }
        XCTAssertEqual(s, Self.now)
        XCTAssertEqual(e, Self.now)
    }

    func test_makeCustomPeriod_fullyPreRegistration_collapsesToInstantAtRegistration() {
        let result = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: makeDate(2015, 1, 1),
            end: makeDate(2015, 6, 1),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        guard case .custom(let s, let e) = result else { return XCTFail("expected .custom") }
        XCTAssertEqual(s, Self.registeredAt)
        XCTAssertEqual(e, Self.registeredAt)
    }

    // MARK: - isCustomDirty

    func test_isCustomDirty_unchangedFromPresetInitial_isDirtyButLegal() {
        // When initial is a preset, *any* legal range is treated as
        // dirty — applying would switch the period from preset to
        // custom (different semantics, even at the same dates).
        let (initStart, initEnd) = ChartsPeriodSheetEngine.initialDraftRange(
            for: .thisMonth,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        let dirty = ChartsPeriodSheetEngine.isCustomDirty(
            draftStart: initStart,
            draftEnd: initEnd,
            initialPeriod: .thisMonth,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(dirty)
    }

    func test_isCustomDirty_unchangedFromCustomInitial_isFalse() {
        let initialCustom = ChartsPeriod.custom(
            start: makeDate(2025, 3, 1),
            end: makeDate(2025, 3, 15)
        )
        let dirty = ChartsPeriodSheetEngine.isCustomDirty(
            draftStart: makeDate(2025, 3, 1),
            draftEnd: makeDate(2025, 3, 15),
            initialPeriod: initialCustom,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(dirty)
    }

    func test_isCustomDirty_movedFromCustomInitial_isTrue() {
        let initialCustom = ChartsPeriod.custom(
            start: makeDate(2025, 3, 1),
            end: makeDate(2025, 3, 15)
        )
        let dirty = ChartsPeriodSheetEngine.isCustomDirty(
            draftStart: makeDate(2025, 3, 1),
            draftEnd: makeDate(2025, 3, 20), // moved
            initialPeriod: initialCustom,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertTrue(dirty)
    }

    func test_isCustomDirty_degenerateRange_isFalse() {
        // Same start / end — engine collapses, can't be applied.
        let dirty = ChartsPeriodSheetEngine.isCustomDirty(
            draftStart: makeDate(2025, 3, 15),
            draftEnd: makeDate(2025, 3, 15),
            initialPeriod: .thisMonth,
            registeredAt: Self.registeredAt,
            now: Self.now,
            calendar: Self.calendar
        )
        XCTAssertFalse(dirty)
    }

    // MARK: - Picker bounds

    func test_startBounds_areRegisteredAt_to_draftEnd() {
        let bounds = ChartsPeriodSheetEngine.startBounds(
            draftEnd: makeDate(2025, 3, 15),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        XCTAssertEqual(bounds.lowerBound, Self.registeredAt)
        XCTAssertEqual(bounds.upperBound, makeDate(2025, 3, 15))
    }

    func test_startBounds_capDraftEndAtNow() {
        // If somehow the draftEnd drifted past now, picker still
        // can't allow start > now.
        let bounds = ChartsPeriodSheetEngine.startBounds(
            draftEnd: makeDate(2030, 1, 1),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        XCTAssertEqual(bounds.upperBound, Self.now)
    }

    func test_endBounds_areDraftStart_to_now() {
        let bounds = ChartsPeriodSheetEngine.endBounds(
            draftStart: makeDate(2025, 3, 1),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        XCTAssertEqual(bounds.lowerBound, makeDate(2025, 3, 1))
        XCTAssertEqual(bounds.upperBound, Self.now)
    }

    func test_endBounds_floorsAtRegisteredAt_whenDraftStartBelowRegistration() {
        // Defensive: shouldn't normally happen because startBounds
        // floors at registeredAt, but if a caller supplied a stale
        // draftStart, the end-picker bounds still have to make sense.
        let bounds = ChartsPeriodSheetEngine.endBounds(
            draftStart: makeDate(2015, 1, 1),
            registeredAt: Self.registeredAt,
            now: Self.now
        )
        XCTAssertEqual(bounds.lowerBound, Self.registeredAt)
    }
}

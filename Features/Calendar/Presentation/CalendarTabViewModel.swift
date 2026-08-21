import Foundation
import Observation

/// View-model for the Calendar tab (C53).
///
/// Responsibilities
/// ----------------
///
/// 1. Observe `RecordRepository.observeAll()` so the heatmap and the
///    day-detail list re-render the moment a record is added /
///    edited / deleted on this device or another.
/// 2. Own the calendar navigation state — `displayedMonth` (always
///    normalised to the first instant of a month in the view's
///    calendar) and `selectedDay` (always normalised to
///    `calendar.startOfDay`).
/// 3. Enforce navigation bounds: the user cannot pan earlier than
///    the month containing `registeredAt` and cannot pan into the
///    future. Today is always reachable; future months are not.
/// 4. Expose two derived projections, both computed from the live
///    `records` snapshot:
///    - `daysData` → per-day decoration dictionary for the month
///      grid (heatmap dots + dominant drink type).
///    - `recordsForSelectedDay()` → flat newest-first list for the
///      day-detail section under the grid.
/// 5. Surface `deleteRecord(_:)` so the day-detail row swipe action
///    can remove records without bouncing through another VM. Errors
///    map to `CalendarError` for the top-level banner.
///
/// What this VM intentionally does *not* do
/// ----------------------------------------
///
/// - **No persistence of `displayedMonth` or `selectedDay`.**
///   Apple's Calendar.app and Health open on "today" every launch —
///   we follow the same convention. Persisting either would make
///   "open the app on May 9 and see April" very easy to ship by
///   accident.
/// - **No FX / measure / groupBy state.** The Calendar tab is a
///   chronological lens, not an analytical one — those concerns
///   belong to `ChartsViewModel`.
/// - **No optimistic local mutation on delete.** Like
///   `ChartsViewModel.deleteRecord`, we trust `observeAll()` to push
///   the new snapshot once the repo confirms. Optimistic removal
///   would race with the live stream and risk re-appearing rows
///   when the snapshot lands.
@MainActor
@Observable
public final class CalendarTabViewModel {

    // MARK: - Dependencies (immutable)

    private let userID: String
    private let recordRepository: any RecordRepository
    private let userDrinkTypeRepository: any UserDrinkTypeRepository
    private let userDrinkSizeRepository: any UserDrinkSizeRepository
    /// Earliest selectable / displayable instant for this user.
    /// Exposed (rather than kept private) so the SwiftUI custom
    /// grid (`CalendarMonthGrid`, polish v3) can disable cells
    /// before the registration day directly without going
    /// through reflection.
    public let registeredAt: Date
    /// Calendar used for **all** date arithmetic in the tab — month
    /// boundaries, day buckets, navigation bounds. Held here so
    /// `daysData` and the UI layer share one authority and never
    /// disagree on `firstWeekday` / time zone.
    public let calendar: Calendar
    private let clock: @Sendable () -> Date
    /// C98.1 — see `HomeViewModel.onRecordDeleted` for rationale.
    private let onRecordDeleted: (@MainActor () -> Void)?

    // MARK: - State

    /// Live snapshot from `observeAll()`. Sorted by repository
    /// (no guarantee of order — derived projections sort
    /// themselves where it matters).
    public private(set) var records: [Record] = []

    /// Live snapshot of the user's custom drink types. Drives the
    /// emoji glyph + display name used by `ChartsRecordRow` for
    /// records that reference a `userDefined` drink. Updated by an
    /// independent `observe(userID:)` loop so the day-detail list
    /// reflects renames / additions immediately.
    public private(set) var customDrinkTypes: [UserDrinkType] = []

    /// Live snapshot of the user's custom drink sizes. Only the
    /// record-detail sheet (C101a) reads these — `ChartsRecordRow`
    /// still resolves sizes against the system catalog alone — but
    /// the detail screen is where a "375 ml" the user defined
    /// themselves has to survive the round trip.
    public private(set) var customDrinkSizes: [UserDrinkSize] = []

    /// Currently displayed month, **normalised to the first
    /// instant of that month** in `calendar`. Mutated only via
    /// `goToPreviousMonth()` / `goToNextMonth()` / `jumpTo(month:)`
    /// so we have a single point that can clamp to bounds.
    public private(set) var displayedMonth: Date

    /// Currently selected day, **normalised to
    /// `calendar.startOfDay`**, or `nil` when the user is in
    /// "month overview" mode (no day-detail panel). The initial
    /// value is today so the first frame shows today's records
    /// without the user having to tap.
    public private(set) var selectedDay: Date?

    /// `true` until the first `observeAll()` snapshot arrives.
    /// The view shows a skeleton until then so the empty-state
    /// graphic doesn't blink before populated data lands.
    public private(set) var isLoading: Bool = true

    /// Top-level error banner state (mirrors `ChartsViewModel`'s
    /// pattern). Cleared by the user via `dismissTopLevelError()`.
    public private(set) var topLevelError: CalendarError?

    // MARK: - Init

    /// - Parameters:
    ///   - userID: Authenticated user. Scopes the custom drink
    ///     types observer.
    ///   - registeredAt: User's account creation date — the floor
    ///     for backwards navigation. Comes from
    ///     `UserProfile.createdAt`.
    ///   - recordRepository: Source of truth for records.
    ///   - userDrinkTypeRepository: Live source for the user's
    ///     custom drink types; used by `ChartsRecordRow` (C55) to
    ///     render emoji + display name for `userDefined` drinks.
    ///   - clock: Test seam.
    ///   - calendar: Test seam — controls `firstWeekday`, time
    ///     zone, and DST behaviour for every derived projection.
    public init(
        userID: String,
        registeredAt: Date,
        recordRepository: any RecordRepository,
        userDrinkTypeRepository: any UserDrinkTypeRepository = InMemoryUserDrinkTypeRepository(),
        userDrinkSizeRepository: any UserDrinkSizeRepository = InMemoryUserDrinkSizeRepository(),
        clock: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current,
        onRecordDeleted: (@MainActor () -> Void)? = nil
    ) {
        self.userID = userID
        self.registeredAt = registeredAt
        self.recordRepository = recordRepository
        self.userDrinkTypeRepository = userDrinkTypeRepository
        self.userDrinkSizeRepository = userDrinkSizeRepository
        self.clock = clock
        self.calendar = calendar
        self.onRecordDeleted = onRecordDeleted

        let now = clock()
        // Initial displayedMonth = month of "now" (always within
        // bounds — registeredAt ≤ now is a system invariant).
        self.displayedMonth = Self.startOfMonth(for: now, calendar: calendar)
        // Default selection: today. Lets the day-detail list show
        // something on first frame without an extra tap. The user
        // can deselect via the second-tap toggle (matches Apple
        // Calendar.app's deselect-on-second-tap pattern).
        self.selectedDay = calendar.startOfDay(for: now)
    }

    // MARK: - Lifecycle

    /// Entry point invoked from `CalendarTabView.task`. Re-runs each
    /// time SwiftUI re-spawns the host's task — typically every time
    /// the user re-selects the Calendar tab (iOS 18 cancels `.task`
    /// on the previously-visible tab and re-runs it on re-selection).
    ///
    /// Streams (records + custom drink types) are launched on every
    /// cycle. When the host's task is cancelled, the loops exit,
    /// `AsyncStream.onTermination` removes the underlying Firestore
    /// listener, and the next cycle binds fresh listeners. C90.b
    /// fix: prior versions gated the whole method behind a
    /// `hasStarted` boolean, which left the VM permanently detached
    /// from Firestore after the first tab switch round-trip — see
    /// Phase 8.5 issues #5/#18.
    public func start() async {
        async let recordsLoop: Void = observeRecords()
        async let drinkTypesLoop: Void = observeCustomDrinkTypes()
        async let drinkSizesLoop: Void = observeCustomDrinkSizes()
        _ = await (recordsLoop, drinkTypesLoop, drinkSizesLoop)
    }

    private func observeRecords() async {
        for await snapshot in recordRepository.observeAll() {
            records = snapshot
            // Flip `isLoading` only on the first emission. Live
            // refreshes after the initial load aren't "loading"
            // and shouldn't re-show the skeleton.
            if isLoading { isLoading = false }
        }
    }

    private func observeCustomDrinkTypes() async {
        for await snapshot in userDrinkTypeRepository.observe(userID: userID) {
            customDrinkTypes = snapshot
        }
    }

    private func observeCustomDrinkSizes() async {
        for await snapshot in userDrinkSizeRepository.observe(userID: userID) {
            customDrinkSizes = snapshot
        }
    }

    public func dismissTopLevelError() {
        topLevelError = nil
    }

    // MARK: - Navigation

    /// True when at least the previous month is partially within
    /// `[registeredAtMonth, nowMonth]`. Disables the back chevron
    /// at the registration month so the user can't pan into a
    /// blank period.
    public var canGoToPreviousMonth: Bool {
        let registeredMonth = Self.startOfMonth(for: registeredAt, calendar: calendar)
        return displayedMonth > registeredMonth
    }

    /// True when at least the next month would land at or before
    /// the current month. Future months are never reachable —
    /// they'd have no records by definition and the heatmap would
    /// be uniformly empty, which is a confusing UI.
    public var canGoToNextMonth: Bool {
        let nowMonth = Self.startOfMonth(for: clock(), calendar: calendar)
        return displayedMonth < nowMonth
    }

    /// Pans one month back. No-op (and no haptic) when
    /// `canGoToPreviousMonth == false`. Selection clears — Apple
    /// Calendar.app deselects when the user pages between months
    /// because keeping a selection from a different month under a
    /// new grid is disorienting.
    public func goToPreviousMonth() {
        guard canGoToPreviousMonth else { return }
        guard let previous = calendar.date(byAdding: .month, value: -1, to: displayedMonth) else { return }
        displayedMonth = Self.startOfMonth(for: previous, calendar: calendar)
        selectedDay = nil
    }

    /// Pans one month forward. No-op when `canGoToNextMonth == false`.
    public func goToNextMonth() {
        guard canGoToNextMonth else { return }
        guard let next = calendar.date(byAdding: .month, value: 1, to: displayedMonth) else { return }
        displayedMonth = Self.startOfMonth(for: next, calendar: calendar)
        selectedDay = nil
    }

    /// `true` when at least one of (a) the displayed month differs
    /// from now-month, or (b) today is not currently selected.
    /// Drives the disabled state of the toolbar "Today" button so
    /// it dims out when the user is already exactly on today —
    /// no point in offering an action that wouldn't change state.
    public var canGoToToday: Bool {
        let now = clock()
        let nowMonth = Self.startOfMonth(for: now, calendar: calendar)
        let todayStart = calendar.startOfDay(for: now)
        if displayedMonth != nowMonth { return true }
        if let selected = selectedDay,
           calendar.isDate(selected, inSameDayAs: todayStart) {
            return false
        }
        return true
    }

    /// Snaps `displayedMonth` to the now-month and selects today.
    /// Unlike `selectDay(today)`, this is **not** a toggle — calling
    /// it always lands on (now-month, today) regardless of prior
    /// selection. Powers the toolbar "Today" button (C55 polish v4).
    public func goToToday() {
        let now = clock()
        let nowMonth = Self.startOfMonth(for: now, calendar: calendar)
        let todayStart = calendar.startOfDay(for: now)
        if displayedMonth != nowMonth {
            displayedMonth = nowMonth
        }
        // Direct assignment, not selectDay() — selectDay would
        // toggle to nil if today is already the selected day, which
        // is the exact opposite of what "Today" should mean.
        selectedDay = todayStart
    }

    /// Jumps to the month containing `month`, clamped to
    /// `[registrationMonth, nowMonth]`. Used by the wheel-picker
    /// sheet (`CalendarMonthYearPickerSheet`, polish v3) for fast
    /// many-month jumps, and reusable for any future flow that
    /// wants to focus a specific month (deep-link, share-link).
    ///
    /// Selection clears for the same reason as
    /// `goToPreviousMonth()` — keeping a selection from the
    /// previous month under a freshly-jumped grid is confusing.
    public func jumpTo(month: Date) {
        let registeredMonth = Self.startOfMonth(for: registeredAt, calendar: calendar)
        let nowMonth = Self.startOfMonth(for: clock(), calendar: calendar)
        let target = Self.startOfMonth(for: month, calendar: calendar)
        let clamped = max(registeredMonth, min(target, nowMonth))
        guard clamped != displayedMonth else { return }
        displayedMonth = clamped
        selectedDay = nil
    }

    // MARK: - Selection

    /// Day-tap behaviour:
    ///
    /// - Tapping a day that **is not** currently selected → select
    ///   it (start-of-day in the view's calendar).
    /// - Tapping a day that **is** currently selected → deselect
    ///   (toggle to `nil`). Matches Apple Calendar.app and the
    ///   legacy `CalendarTabView` behaviour from `ce50ddc`.
    /// - Passing `nil` → deselect explicitly. Used by
    ///   `goToPreviousMonth` / `goToNextMonth` / `jumpTo(month:)`
    ///   to clear stale selections when the month frame changes.
    ///
    /// We deliberately accept any `Date` (not just one inside
    /// `displayedMonth`) — future flows (deep-link, share, search)
    /// might select a day from a different month. Pairing this
    /// with `jumpTo(month:)` lets the caller handle the
    /// auto-switch UX without coupling logic in here.
    public func selectDay(_ day: Date?) {
        guard let day else {
            selectedDay = nil
            return
        }
        let normalised = calendar.startOfDay(for: day)
        if let current = selectedDay, calendar.isDate(current, inSameDayAs: normalised) {
            selectedDay = nil
        } else {
            selectedDay = normalised
        }
    }

    // MARK: - Derived data

    /// Per-day decoration data for `displayedMonth`. Recomputed on
    /// every read because both `records` and `displayedMonth` are
    /// observed properties — SwiftUI invalidates the view that
    /// reads `daysData` only when one of those actually changes.
    /// Keeping it as a computed property (vs cached `let`) avoids
    /// the cache-invalidation bookkeeping with negligible cost
    /// (≤ a few thousand records, single O(N) pass).
    public var daysData: [Date: CalendarDayData] {
        CalendarMonthData.compute(
            records: records,
            displayedMonth: displayedMonth,
            registeredAt: registeredAt,
            now: clock(),
            calendar: calendar
        )
    }

    /// Records for `selectedDay`, sorted **newest first**.
    /// Returns `[]` when no day is selected — the day-detail panel
    /// reads this to decide between "show list" / "show empty
    /// state" / "hide entirely". Same defensive filtering as
    /// `CalendarMonthData.compute` (`>= registeredAt`, `<= now`)
    /// so a dirty repo doesn't surface impossible rows under the
    /// list.
    public func recordsForSelectedDay() -> [Record] {
        guard let day = selectedDay else { return [] }
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        let registeredDayStart = calendar.startOfDay(for: registeredAt)
        let now = clock()

        return records
            .filter { record in
                guard
                    record.date >= dayStart,
                    record.date < dayEnd
                else { return false }
                if record.date < registeredDayStart { return false }
                if record.date > now { return false }
                return true
            }
            .sorted { $0.date > $1.date }
    }

    // MARK: - Mutations

    /// Deletes a record by id. Mirrors `ChartsViewModel.deleteRecord`:
    /// the live `observeAll()` stream pushes a fresh snapshot once
    /// the repo confirms, so we do **not** optimistically pop the
    /// row locally.
    ///
    /// Idempotent at the repository level — calling delete twice
    /// for the same id (e.g. a stale row from a list that hasn't
    /// rebuilt yet) is a no-op rather than an error.
    public func deleteRecord(_ record: Record) async {
        do {
            try await recordRepository.delete(id: record.id)
            // observeAll() will fire and update `records` shortly.
            // C98.1 — fire the global "Removed." toast.
            onRecordDeleted?()
        } catch let error as RecordRepositoryError {
            topLevelError = CalendarError(repositoryError: error)
        } catch {
            topLevelError = .underlying(String(describing: error))
        }
    }

    // MARK: - View helpers

    /// Read-only access for the UI layer — needed to flag today's
    /// cell and to gate future days. Going through the VM (rather
    /// than reading `Date()` from the view) keeps tests hermetic.
    public func now() -> Date { clock() }

    // MARK: - Private helpers

    /// First instant of the month containing `date` in the supplied
    /// calendar. Static so the initialiser (which can't yet read
    /// instance properties) can call it safely.
    private static func startOfMonth(for date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }
}

// MARK: - CalendarError

/// User-visible failures the Calendar screen may render. Lives
/// next to the VM (mirrors `ChartsError`) — we deliberately don't
/// share with `ChartsError` because adding an FX-specific case to
/// `CalendarError` would be wrong, and adding a calendar-specific
/// case to `ChartsError` would be equally wrong. Two small enums
/// beat one bloated one.
public enum CalendarError: Error, Equatable, Sendable {

    /// Repository unreachable on first read with no offline cache.
    case offline

    /// Backend rejected the read or write (security rules
    /// regression). Surfaced as its own case so future regressions
    /// don't silently fall through to `.underlying`.
    case permissionDenied

    /// Anything else.
    case underlying(String)

    init(repositoryError: RecordRepositoryError) {
        switch repositoryError {
        case .notFound:
            // Delete on an already-deleted row — see comment in
            // `deleteRecord(_:)`. We log it as `.underlying` so the
            // banner copy is generic; a happy-path no-op is the
            // correct UX response.
            self = .underlying("notFound on delete")
        case .permissionDenied:
            self = .permissionDenied
        case .offline:
            self = .offline
        case .underlying(let underlying):
            self = .underlying(String(describing: underlying))
        }
    }
}

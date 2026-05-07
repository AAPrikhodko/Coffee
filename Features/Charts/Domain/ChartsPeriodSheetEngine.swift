import Foundation

/// Pure-core helper backing `ChartsPeriodSheet` (C44).
///
/// The sheet itself is a `View`; the rules about *what* dates pre-fill
/// the custom-range pickers, *how* a user-typed `(start, end)` should
/// be normalised before becoming a `ChartsPeriod.custom`, and *whether*
/// the Apply button should be enabled are all extracted here so they
/// can be unit-tested without booting SwiftUI.
///
/// Why a separate engine
/// ---------------------
///
/// `ChartsPeriod.interval(now:registeredAt:)` already clamps a
/// `.custom` to the legal `[registeredAt, now]` window. But the sheet
/// needs the **raw** start/end to (a) seed the pickers when the user
/// re-opens it, and (b) drive the `chipPresentation(...)` literal
/// shown in the period-nav header. If the sheet handed the unclamped
/// dates back to the view model unchanged, the chip would happily
/// render "1 Jan 2018 – 5 May 2030" while the actual chart used
/// "registeredAt → now". This engine is the single seam where we
/// reconcile the two: clamp once, store and display the same value.
public enum ChartsPeriodSheetEngine {

    // MARK: - Initial draft range

    /// Returns the `(start, end)` pair the custom-range pickers should
    /// be pre-filled with when the sheet opens.
    ///
    /// For preset periods we resolve the period to its current
    /// interval — so opening the sheet on `.thisMonth` shows
    /// "1 May → today" in the pickers, ready for the user to nudge
    /// either edge into a `.custom`. For `.custom` we take the raw
    /// (unclamped) stored dates so re-opening the sheet shows what
    /// the user actually typed last time, even if the legal window
    /// has shifted in the meantime.
    public static func initialDraftRange(
        for period: ChartsPeriod,
        registeredAt: Date,
        now: Date,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date) {
        switch period {
        case .custom(let start, let end):
            // Order-normalise — the user might have stored an inverted
            // range from a buggy older build; downstream picker logic
            // assumes start ≤ end.
            let lo = min(start, end)
            let hi = max(start, end)
            return (lo, hi)
        case .thisWeek, .thisMonth, .thisYear, .allTime:
            let interval = period.interval(now: now, registeredAt: registeredAt, calendar: calendar)
            return (interval.start, interval.end)
        }
    }

    // MARK: - Build a `.custom` from picker values

    /// Builds a `ChartsPeriod.custom(start:end:)` from the user's
    /// picker values, normalised:
    ///
    /// 1. If `start > end` we silently swap them — both pickers are
    ///    bidirectional, so this matches a hand-corrected input
    ///    rather than rejecting a "wrong-order" pick.
    /// 2. If the **whole** range is pre-`registeredAt` we collapse
    ///    to a single instant at `registeredAt`. If the whole range
    ///    is post-`now` we collapse to a single instant at `now`.
    ///    These are the same boundary points `ChartsPeriod.interval`
    ///    falls back to, so chip text and aggregate stay in sync.
    /// 3. Otherwise (the legal window `[registeredAt, now]` overlaps
    ///    the user's range), we clamp `start` up to `registeredAt`
    ///    and `end` down to `now`.
    public static func makeCustomPeriod(
        start: Date,
        end: Date,
        registeredAt: Date,
        now: Date
    ) -> ChartsPeriod {
        let ordered = (lo: min(start, end), hi: max(start, end))
        if ordered.hi < registeredAt {
            return .custom(start: registeredAt, end: registeredAt)
        }
        if ordered.lo > now {
            return .custom(start: now, end: now)
        }
        let clampedStart = max(ordered.lo, registeredAt)
        let clampedEnd = min(ordered.hi, now)
        return .custom(start: clampedStart, end: clampedEnd)
    }

    // MARK: - Apply-CTA enablement

    /// `true` when the user has nudged either picker away from the
    /// initial draft *and* the resulting range is non-degenerate
    /// (start < end after clamping).
    ///
    /// The sheet uses this to enable/disable the "Apply custom range"
    /// CTA: presets are committed via row-tap, but custom needs an
    /// explicit confirm so the user can adjust both edges before
    /// committing.
    public static func isCustomDirty(
        draftStart: Date,
        draftEnd: Date,
        initialPeriod: ChartsPeriod,
        registeredAt: Date,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        let (initialStart, initialEnd) = initialDraftRange(
            for: initialPeriod,
            registeredAt: registeredAt,
            now: now,
            calendar: calendar
        )
        let proposed = makeCustomPeriod(
            start: draftStart,
            end: draftEnd,
            registeredAt: registeredAt,
            now: now
        )
        guard case .custom(let propStart, let propEnd) = proposed else { return false }
        // Sheet shouldn't apply a degenerate range.
        guard propStart < propEnd else { return false }
        // If the user landed exactly on the initial draft, nothing to apply.
        if propStart == initialStart && propEnd == initialEnd && initialPeriod.isPreset == false {
            return false
        }
        // For preset initial: any custom range different from the
        // resolved interval is considered dirty (because applying
        // would switch the period type from preset → custom).
        return true
    }

    // MARK: - Picker bounds

    /// Lower / upper bounds the start-date picker should accept.
    /// Bounded by `[registeredAt, draftEnd]` so the user can't pick
    /// a start later than the current end (would produce an inverted
    /// range mid-edit).
    public static func startBounds(
        draftEnd: Date,
        registeredAt: Date,
        now: Date
    ) -> ClosedRange<Date> {
        let upper = min(draftEnd, now)
        let lower = min(registeredAt, upper) // defensive: registeredAt > now impossible in prod
        return lower...upper
    }

    /// Lower / upper bounds the end-date picker should accept.
    /// Bounded by `[draftStart, now]`.
    public static func endBounds(
        draftStart: Date,
        registeredAt: Date,
        now: Date
    ) -> ClosedRange<Date> {
        let lower = max(draftStart, registeredAt)
        let upper = max(lower, now)
        return lower...upper
    }
}

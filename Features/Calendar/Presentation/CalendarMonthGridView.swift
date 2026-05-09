import SwiftUI
import UIKit

/// SwiftUI bridge to `UICalendarView` for the Calendar tab month grid (C54).
///
/// Why a UIKit bridge
/// ------------------
///
/// Phase 5 kickoff (D17) settled on `UICalendarView` over a custom
/// `LazyVGrid`. Reasons, recapped:
///
/// 1. **UI consistency.** `AddRecordView` and `ChartsPeriodSheet`
///    already use `DatePicker(.compact)` which expands into Apple's
///    own grid in a popover. A custom grid in the Calendar tab
///    would visually disagree with two existing date surfaces.
/// 2. **Free behaviour.** Native inline year/month picker (header
///    tap), proper RTL handling, dynamic-type sizing, accessibility
///    rotor, swipe-between-months gesture, today highlight — all
///    ship with `UICalendarView` and would have to be rebuilt by
///    hand.
/// 3. **Tradeoff we accepted.** `UICalendarView` is closed-source
///    UIKit — we cannot tint the day-cell background, only attach a
///    `Decoration` underneath the numeral. We compensate with the
///    **dots-count** heatmap (D19): 1-3 dots + tiny "+" overflow
///    indicator, which is exactly the pattern Apple Calendar.app
///    uses for events.
///
/// What this view exposes
/// ----------------------
///
/// - **Reads:** `viewModel.daysData` (decoration source),
///   `viewModel.displayedMonth` (visible month sync),
///   `viewModel.selectedDay` (selection sync), navigation bounds
///   (`registeredAt..now`) for the native `availableDateRange`.
/// - **Writes back:** `viewModel.selectDay(_:)` on tap,
///   `viewModel.jumpTo(month:)` on swipe / inline-picker month change.
///
/// All UIKit state lives in `Coordinator`. `updateUIView` does the
/// minimum work to keep the native view in sync with the latest
/// observed VM state — see the diff comments inside `updateUIView`
/// for the cycle-avoidance logic.
struct CalendarMonthGridView: UIViewRepresentable {

    /// Owned by the parent (`CalendarTabView`). We don't take a
    /// `@Bindable` because we never mutate the VM directly from a
    /// SwiftUI binding — every write goes through a typed VM
    /// method (`selectDay`, `jumpTo`) so future call-sites get the
    /// same clamps and side effects.
    let viewModel: CalendarTabViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeUIView(context: Context) -> UICalendarView {
        let calendarView = UICalendarView()
        calendarView.calendar = viewModel.calendar
        calendarView.locale = Locale.current
        calendarView.fontDesign = .rounded
        calendarView.delegate = context.coordinator
        calendarView.tintColor = UIColor(Color.app.brandPrimary)

        // Bound to [start-of-month(registeredAt), end-of-month(now)]
        // so the native swipe-between-months gesture and the inline
        // year/month picker can never offer an empty future month
        // or a month before the user signed up.
        calendarView.availableDateRange = Self.availableDateRange(for: viewModel)

        // Single-date selection. UICalendarView allows a `nil`
        // selection (no day highlighted) — we surface that as
        // "month overview" mode in the VM.
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        calendarView.selectionBehavior = selection
        context.coordinator.selectionBehavior = selection

        // Initial month + selection from VM. After this point all
        // syncing happens in updateUIView.
        calendarView.setVisibleDateComponents(
            Self.dateComponentsForMonth(viewModel.displayedMonth, calendar: viewModel.calendar),
            animated: false
        )
        if let selectedDay = viewModel.selectedDay {
            selection.setSelected(
                Self.dateComponentsForDay(selectedDay, calendar: viewModel.calendar),
                animated: false
            )
        }

        return calendarView
    }

    func updateUIView(_ calendarView: UICalendarView, context: Context) {
        let coordinator = context.coordinator

        // Range can grow over time (the user crossed midnight while
        // the app was open → end-of-month moved forward) so we
        // re-apply on every update. The setter is cheap when the
        // range is unchanged.
        let range = Self.availableDateRange(for: viewModel)
        if calendarView.availableDateRange != range {
            calendarView.availableDateRange = range
        }

        // Sync visible month if the VM moved it (chevron tap,
        // jumpTo). Skip when UIKit already shows that month — the
        // didChangeVisibleDateComponentsFrom callback would
        // otherwise re-fire and we'd double-emit.
        let targetMonthComponents = Self.dateComponentsForMonth(
            viewModel.displayedMonth,
            calendar: viewModel.calendar
        )
        let currentlyVisible = calendarView.visibleDateComponents
        if targetMonthComponents.year != currentlyVisible.year
            || targetMonthComponents.month != currentlyVisible.month {
            calendarView.setVisibleDateComponents(targetMonthComponents, animated: true)
        }

        // Sync selection. setSelected(nil) clears the highlight —
        // matches our "month overview" mode.
        if let selection = coordinator.selectionBehavior {
            let targetSelection = viewModel.selectedDay.map {
                Self.dateComponentsForDay($0, calendar: viewModel.calendar)
            }
            if !Self.areSameDay(selection.selectedDate, targetSelection) {
                selection.setSelected(targetSelection, animated: true)
            }
        }

        // Reload decorations only for days that changed since the
        // last render. We diff by recordCount + dominantDrinkTypeID,
        // which are the two inputs to the dot row. Keys present in
        // either snapshot but not both are also reloaded so the
        // "last record on a day deleted" → "no decoration" path
        // visibly clears.
        let nextDays = viewModel.daysData
        let changedKeys = Self.changedDayKeys(previous: coordinator.lastAppliedDays, next: nextDays)
        coordinator.lastAppliedDays = nextDays
        if !changedKeys.isEmpty {
            let components = changedKeys.map {
                Self.dateComponentsForDay($0, calendar: viewModel.calendar)
            }
            calendarView.reloadDecorations(forDateComponents: components, animated: false)
        }
    }

    // MARK: - Static helpers

    /// `availableDateRange` for the underlying `UICalendarView`.
    /// Half-open semantics from the VM (registeredAt-month start to
    /// now-month start) get expanded to include the entirety of the
    /// "now" month, so the user can still tap days in the current
    /// month near month-end (which `>= now` would otherwise exclude).
    /// `UICalendarView`'s `availableDateRange` clamps by day, not
    /// hour, so we don't have to pin to "now-the-instant".
    static func availableDateRange(for viewModel: CalendarTabViewModel) -> DateInterval {
        let calendar = viewModel.calendar
        let now = viewModel.now()
        // Floor at start-of-day(registeredAt) so the registration day
        // itself is selectable.
        let start = calendar.startOfDay(for: viewModel.registeredAt)
        // Ceiling at end-of-month(now) — the native swipe gesture
        // works at month granularity.
        let nowMonth = calendar.dateInterval(of: .month, for: now)?.end
            ?? now.addingTimeInterval(86_400)
        return DateInterval(start: start, end: nowMonth)
    }

    static func dateComponentsForMonth(_ date: Date, calendar: Calendar) -> DateComponents {
        calendar.dateComponents([.year, .month], from: date)
    }

    static func dateComponentsForDay(_ date: Date, calendar: Calendar) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: date)
    }

    static func areSameDay(_ lhs: DateComponents?, _ rhs: DateComponents?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case (let lhs?, let rhs?):
            return lhs.year == rhs.year && lhs.month == rhs.month && lhs.day == rhs.day
        default:
            return false
        }
    }

    /// Set of day-keys whose decoration must be reloaded because
    /// their dot data changed since the last `updateUIView` pass.
    /// Two days are "the same" iff both `recordCount` and
    /// `dominantDrinkTypeID` match — those are the only inputs to
    /// the dot view, so anything else is a wasted reload.
    static func changedDayKeys(
        previous: [Date: CalendarDayData],
        next: [Date: CalendarDayData]
    ) -> Set<Date> {
        var changed: Set<Date> = []
        let allKeys = Set(previous.keys).union(next.keys)
        for key in allKeys {
            switch (previous[key], next[key]) {
            case (nil, _?), (_?, nil):
                changed.insert(key)
            case (let p?, let n?):
                if p.recordCount != n.recordCount
                    || p.dominantDrinkTypeID != n.dominantDrinkTypeID {
                    changed.insert(key)
                }
            case (nil, nil):
                continue
            }
        }
        return changed
    }
}

// MARK: - Coordinator

extension CalendarMonthGridView {

    /// Bridges UIKit callbacks back to the VM and holds the small
    /// pieces of UIKit-only state (`selectionBehavior`,
    /// `lastAppliedDays`) that don't belong on the SwiftUI struct
    /// because it's recreated on every body refresh.
    @MainActor
    final class Coordinator: NSObject, UICalendarSelectionSingleDateDelegate, UICalendarViewDelegate {

        let viewModel: CalendarTabViewModel
        var selectionBehavior: UICalendarSelectionSingleDate?
        /// Snapshot of `viewModel.daysData` last fed into the
        /// native view. We diff against it in `updateUIView` so
        /// `reloadDecorations` only touches days that actually
        /// changed.
        var lastAppliedDays: [Date: CalendarDayData] = [:]

        init(viewModel: CalendarTabViewModel) {
            self.viewModel = viewModel
        }

        // MARK: Selection

        func dateSelection(
            _ selection: UICalendarSelectionSingleDate,
            didSelectDate dateComponents: DateComponents?
        ) {
            // `nil` arrives when the user taps the currently
            // selected day — UICalendarView's intrinsic toggle.
            // VM's selectDay(_:) handles both branches (nil
            // → clear; concrete date → toggle).
            guard let dateComponents,
                  let date = viewModel.calendar.date(from: dateComponents) else {
                viewModel.selectDay(nil)
                return
            }
            viewModel.selectDay(date)
        }

        // MARK: Visible-month tracking

        func calendarView(
            _ calendarView: UICalendarView,
            didChangeVisibleDateComponentsFrom previousDateComponents: DateComponents
        ) {
            // Forward swipe-between-months and inline-picker month
            // changes to the VM. `jumpTo(month:)` is idempotent
            // for unchanged months, so when the *VM* triggered the
            // visible change (chevron tap → setVisibleDateComponents
            // → this callback) we don't infinite-loop.
            let new = calendarView.visibleDateComponents
            guard let newDate = viewModel.calendar.date(from: new) else { return }
            viewModel.jumpTo(month: newDate)
        }

        // MARK: Decorations

        func calendarView(
            _ calendarView: UICalendarView,
            decorationFor dateComponents: DateComponents
        ) -> UICalendarView.Decoration? {
            guard let date = viewModel.calendar.date(from: dateComponents) else { return nil }
            let dayKey = viewModel.calendar.startOfDay(for: date)
            guard let dayData = viewModel.daysData[dayKey] else { return nil }

            let color = AppPalette.drinkColor(token: dayData.dominantDrinkTypeID ?? "")
            let dotCount = dayData.dotCount
            let hasOverflow = dayData.hasOverflow

            return .customView {
                CalendarDotRowView(
                    dotCount: dotCount,
                    hasOverflow: hasOverflow,
                    dotColor: UIColor(color)
                )
            }
        }
    }
}

// MARK: - Dot row UIView

/// Small horizontal stack of coloured dots that decorates a day cell.
///
/// Layout: 1-3 circles (`dotSize × dotSize`) + an optional tiny "+"
/// glyph after the third circle when `hasOverflow == true`. All
/// circles use the same `dotColor` (the day's dominant drink type)
/// so the cell reads as one visual unit, matching D19 of the kickoff.
///
/// We construct this as a plain `UIView` (not a `UIStackView`) so we
/// can set an exact `intrinsicContentSize` — `UICalendarView` lays
/// out decorations using the natural size of the returned view, and
/// stack views can shrink under low priority and end up offset.
final class CalendarDotRowView: UIView {

    /// Visual size constants. Tuned against `UICalendarView`'s day-
    /// cell footprint (~44pt wide × ~46pt tall). Three 5pt dots
    /// with 2pt spacing → 19pt row, fits comfortably under the
    /// numeral without crowding adjacent days.
    private static let dotSize: CGFloat = 5
    private static let dotSpacing: CGFloat = 2
    /// "+" glyph font size. Smaller than the body cell text so the
    /// overflow indicator reads as secondary information.
    private static let overflowFontSize: CGFloat = 8

    init(dotCount: Int, hasOverflow: Bool, dotColor: UIColor) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear

        let clamped = max(0, min(dotCount, CalendarMonthData.maxDots))
        var x: CGFloat = 0

        for _ in 0..<clamped {
            let dot = UIView(frame: CGRect(
                x: x, y: 0, width: Self.dotSize, height: Self.dotSize
            ))
            dot.backgroundColor = dotColor
            dot.layer.cornerRadius = Self.dotSize / 2
            dot.layer.cornerCurve = .circular
            addSubview(dot)
            x += Self.dotSize + Self.dotSpacing
        }

        if hasOverflow {
            let overflow = UILabel(frame: .zero)
            overflow.text = "+"
            overflow.font = UIFont.systemFont(
                ofSize: Self.overflowFontSize, weight: .semibold
            )
            overflow.textColor = dotColor
            overflow.sizeToFit()
            overflow.frame.origin = CGPoint(x: x, y: -1)
            addSubview(overflow)
            x += overflow.frame.width
        } else if clamped > 0 {
            // Trim the trailing spacing we added after the last dot.
            x -= Self.dotSpacing
        }

        frame.size = CGSize(width: max(x, 1), height: Self.dotSize)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: bounds.width, height: bounds.height)
    }
}

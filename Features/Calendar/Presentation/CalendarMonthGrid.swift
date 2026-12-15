import SwiftUI

/// Pure-core layout helpers for the custom Calendar tab month grid (C55 polish v3).
///
/// Why pure
/// --------
///
/// Both the day-by-day slot array (incl. leading / trailing blanks
/// to fill out 6-week rows) and the rotated-by-`firstWeekday`
/// weekday header symbols are deterministic functions of
/// `(month, calendar)`. Keeping them out of the SwiftUI view body
/// means we can unit-test the tricky stuff (DST month boundaries,
/// `firstWeekday = 7` locales, leap Februaries that fit in five
/// rows) without rendering anything.
public enum CalendarMonthLayout {

    /// Maximum cell count when a month spans the full 6 weeks
    /// (e.g. May 2026 starting Friday with 31 days). The actual
    /// returned grid trims to 4 / 5 / 6 rows depending on the
    /// shape of `month` — see `gridDays(for:calendar:)`.
    public static let maxGridSlotCount = 42

    /// 28, 35 **or** 42 `Date?` slots representing the visible
    /// grid for `month`. `nil` for cells before the 1st of `month`
    /// and after the month's last day. Bucket dates are normalised
    /// to `calendar.startOfDay`.
    ///
    /// Algorithm:
    ///  1. Resolve start-of-month → its weekday → number of leading
    ///     blanks (gap between `firstWeekday` and that weekday).
    ///  2. Allocate 42 slots, walk forward day-by-day populating
    ///     concrete dates.
    ///  3. Trim any trailing whole-week of `nil`s. February non-leap
    ///     years aligned with `firstWeekday` collapse to 28 slots
    ///     (4 rows); typical short months land at 35 (5 rows);
    ///     long-spanning months stay at 42 (6 rows).
    ///
    /// **Why dynamic.** C55 polish v3 originally pinned the grid to
    /// 42 slots "for visual stability" — but that left an empty
    /// 6th row floating below 5-row months (e.g. April 2026), a
    /// ~48pt visual gap that the user reported as "огромный
    /// промежуток". Apple Calendar.app on iPhone is dynamic too;
    /// the grid height pulses on month swap, animated via
    /// `CalendarMonthGrid.body`'s `.snappy` modifier. Accepted
    /// tradeoff in polish v5.3.
    ///
    /// Always returns ≥ 28 slots and a multiple of 7 (the count
    /// is the row total × 7). Returns `[nil] * 28` on a degenerate
    /// calendar rather than throwing — the caller is a SwiftUI
    /// view and would render an empty grid anyway.
    public static func gridDays(for month: Date, calendar: Calendar) -> [Date?] {
        guard
            let monthInterval = calendar.dateInterval(of: .month, for: month),
            let dayRange = calendar.range(of: .day, in: .month, for: month)
        else {
            return Array(repeating: nil, count: 28)
        }

        let firstOfMonth = monthInterval.start
        let firstWeekday = calendar.firstWeekday        // 1...7 (Sun=1 in Gregorian)
        let monthFirstWeekday = calendar.component(.weekday, from: firstOfMonth)
        // Distance from the user's first-of-week to the 1st of the
        // month. `+ 7` then `% 7` keeps the result in [0, 7) when
        // either side wraps (e.g. firstWeekday=2 (Mon), 1st falls
        // on Sunday → 6 leading blanks).
        let leadingBlanks = (monthFirstWeekday - firstWeekday + 7) % 7

        var slots: [Date?] = Array(repeating: nil, count: maxGridSlotCount)
        for offset in 0..<dayRange.count {
            let slotIndex = leadingBlanks + offset
            guard slotIndex < maxGridSlotCount else { break }
            slots[slotIndex] = calendar.date(byAdding: .day, value: offset, to: firstOfMonth)
                .map { calendar.startOfDay(for: $0) }
        }

        // Trim trailing whole-week-of-`nil`s. Loop guards on
        // `> 7` so we never collapse below a single visible row,
        // which would render as "no calendar" and confuse users.
        // In practice the minimum is 28 (4 rows): only February
        // non-leap years aligned with `firstWeekday` reach it.
        while slots.count > 7, slots.suffix(7).allSatisfy({ $0 == nil }) {
            slots.removeLast(7)
        }
        return slots
    }

    /// Localised short weekday symbols, rotated so element 0 is
    /// `calendar.firstWeekday`. E.g. en_US returns `["S", "M", "T",
    /// "W", "T", "F", "S"]` (Sun-first); ru_RU returns `["П", "В",
    /// "С", "Ч", "П", "С", "В"]` (Mon-first).
    public static func orderedWeekdaySymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return symbols }
        let rotation = calendar.firstWeekday - 1
        return Array(symbols[rotation...] + symbols[..<rotation])
    }

    /// Distance from `month` (start-of-month) to the next month
    /// strictly forward. Used by the swipe gesture to know how many
    /// `goToNextMonth()` calls a single big swipe would cost. We
    /// always advance one month per swipe — multi-month flicks are
    /// non-Apple-native — but the helper keeps the math centralised.
    public static func monthsBetween(_ a: Date, _ b: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.month], from: a, to: b).month ?? 0
    }
}

/// Custom SwiftUI month grid — replacement for the C54 `UICalendarView`
/// bridge after three failed polish attempts (see polish v3 thread).
///
/// Shape (top-down):
///
/// 1. **Month header** — tap-able "May 2026 ›" + back/forward chevrons.
///    Tap on the title presents a wheel-picker sheet for fast jumps
///    across many months / years.
/// 2. **Weekday header** — `MON TUE WED…` rotated to the user's
///    `firstWeekday`, uppercase + tracking + `textTertiary`.
/// 3. **Day grid** — 6×7 `LazyVGrid` of `CalendarDayCell` with
///    today highlight, selected ring, future-day dim, dot row, and
///    a subtle warm tint for "had-a-coffee" days.
/// 4. **Swipe-between-months** — horizontal `DragGesture` on the
///    grid, threshold ≈50pt, single month per swipe.
///
/// All drawing happens in plain SwiftUI — no UIViewRepresentable,
/// no `UICalendarView` quirks. This was the whole point of polish
/// v3.
struct CalendarMonthGrid: View {

    @Bindable var viewModel: CalendarTabViewModel

    @State private var monthPickerPresented = false

    private static let columns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 0, alignment: .center),
        count: 7
    )

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            monthHeader
            weekdayHeader
            daysGrid
        }
        .padding(.horizontal, AppSpacing.md)
        .contentShape(Rectangle())
        .gesture(swipeGesture)
        .sheet(isPresented: $monthPickerPresented) {
            CalendarMonthYearPickerSheet(
                initial: viewModel.displayedMonth,
                calendar: viewModel.calendar,
                yearRange: yearRange,
                onConfirm: { newMonth in
                    viewModel.jumpTo(month: newMonth)
                }
            )
            // C55 polish v5 P3: tightened to a custom 280pt detent.
            // `.medium` (≈420pt) left ~180pt of empty padding
            // above and below the wheels — visually wasteful for a
            // pure two-wheel control. 280pt = 196pt wheels +
            // 44pt nav toolbar + ~40pt breathing. Drag indicator
            // surfaced because shorter sheets benefit from a
            // visible affordance.
            .presentationDetents([.height(280)])
            .presentationDragIndicator(.visible)
            // C55 polish v4 P4: solid cream background instead of
            // the default `.regularMaterial`. Material blur looks
            // cottony on top of our warm cream content; an opaque
            // background reads cleanly behind the wheel pickers.
            .presentationBackground(Color.app.sheetBackground)
        }
        .animation(.snappy(duration: 0.22), value: viewModel.displayedMonth)
        .animation(.snappy(duration: 0.18), value: viewModel.selectedDay)
    }

    // MARK: - Month header

    private var monthHeader: some View {
        HStack(spacing: AppSpacing.sm) {
            Button {
                monthPickerPresented = true
            } label: {
                HStack(spacing: AppSpacing.xs) {
                    Text(monthHeaderText)
                        .font(.app.title3.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                    Image(systemName: "chevron.right")
                        .font(.app.subheadline.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(monthHeaderAccessibilityLabel))

            Spacer()

            chevronButton(systemName: "chevron.left", isEnabled: viewModel.canGoToPreviousMonth) {
                viewModel.goToPreviousMonth()
                hapticTick()
            }
            chevronButton(systemName: "chevron.right", isEnabled: viewModel.canGoToNextMonth) {
                viewModel.goToNextMonth()
                hapticTick()
            }
        }
        .padding(.vertical, AppSpacing.xs)
    }

    private func chevronButton(
        systemName: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.app.headline.weight(.semibold))
                .foregroundStyle(isEnabled ? Color.app.textPrimary : Color.app.textTertiary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    // MARK: - Weekday header

    private var weekdayHeader: some View {
        LazyVGrid(columns: Self.columns, spacing: 0) {
            ForEach(
                Array(CalendarMonthLayout.orderedWeekdaySymbols(calendar: viewModel.calendar).enumerated()),
                id: \.offset
            ) { _, symbol in
                Text(symbol)
                    .font(.app.caption2.weight(.semibold))
                    .tracking(0.4)
                    .foregroundStyle(Color.app.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AppSpacing.xs)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Days grid

    private var daysGrid: some View {
        let slots = CalendarMonthLayout.gridDays(
            for: viewModel.displayedMonth,
            calendar: viewModel.calendar
        )
        let now = viewModel.now()
        let calendar = viewModel.calendar
        let registeredDayStart = calendar.startOfDay(for: viewModel.registeredAt)
        let todayStart = calendar.startOfDay(for: now)
        let daysData = viewModel.daysData

        // Iterate over `slots.indices` (not the constant `42`) so
        // the grid renders only the rows the month actually needs
        // — 28 / 35 / 42 cells for 4 / 5 / 6 rows respectively
        // (polish v5.3). Empty trailing slots within a partially-
        // filled row still render as `Color.clear` placeholders to
        // keep weekday columns aligned.
        return LazyVGrid(columns: Self.columns, spacing: AppSpacing.xs) {
            ForEach(slots.indices, id: \.self) { idx in
                if let date = slots[idx] {
                    CalendarDayCell(
                        date: date,
                        dayData: daysData[date],
                        isToday: calendar.isDate(date, inSameDayAs: todayStart),
                        isSelected: viewModel.selectedDay.map { calendar.isDate($0, inSameDayAs: date) } ?? false,
                        isDisabled: date > todayStart || date < registeredDayStart,
                        calendar: calendar,
                        onTap: {
                            viewModel.selectDay(date)
                            hapticTick()
                        }
                    )
                } else {
                    Color.clear.frame(height: CalendarDayCell.cellHeight)
                }
            }
        }
    }

    // MARK: - Swipe

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let dx = value.translation.width
                if dx > 50, viewModel.canGoToPreviousMonth {
                    viewModel.goToPreviousMonth()
                    hapticTick()
                } else if dx < -50, viewModel.canGoToNextMonth {
                    viewModel.goToNextMonth()
                    hapticTick()
                }
            }
    }

    // MARK: - Helpers

    private var monthHeaderText: String {
        Self.monthHeaderFormatter.locale = .current
        Self.monthHeaderFormatter.calendar = viewModel.calendar
        Self.monthHeaderFormatter.timeZone = viewModel.calendar.timeZone
        return Self.monthHeaderFormatter.string(from: viewModel.displayedMonth)
    }

    private var monthHeaderAccessibilityLabel: String {
        // Tappable hint surfaced to VoiceOver — "May 2026, double-tap
        // to jump to another month".
        let title = monthHeaderText
        let action = String(localized: "calendar.monthPicker.a11y.hint")
        return "\(title). \(action)"
    }

    /// Year span the wheel-picker sheet exposes. `[year(registeredAt) … year(now)]`
    /// is enough — no future-year picker needed because future months are
    /// out of bounds anyway.
    private var yearRange: ClosedRange<Int> {
        let calendar = viewModel.calendar
        let lower = calendar.component(.year, from: viewModel.registeredAt)
        let upper = calendar.component(.year, from: viewModel.now())
        return min(lower, upper)...max(lower, upper)
    }

    private func hapticTick() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    private static let monthHeaderFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter
    }()
}

// MARK: - Day cell

/// One day in the month grid.
///
/// Visual stack (back-to-front):
///
/// 1. Subtle warm tint (`brandPrimary.opacity(0.07)`) when the day
///    has at least one record. Apple-cozy "this day had coffee"
///    glance — eye-candy heatmap, not a graded intensity scale (we
///    intentionally chose this over a GitHub-style heatmap to keep
///    the month-grid visual quiet; intensity is conveyed by dot
///    count below).
/// 2. Today / selected ring. Selected wins over today (visually a
///    bigger "you're here" cue).
/// 3. Numeral text — `.system(.body, design: .rounded)` to match
///    `UICalendarView`'s SF Rounded.
/// 4. Dot row — up to 3 dots in the day's dominant drink colour,
///    plus a tiny `+` for overflow. Centered horizontally under
///    the numeral.
struct CalendarDayCell: View {

    let date: Date
    let dayData: CalendarDayData?
    let isToday: Bool
    let isSelected: Bool
    let isDisabled: Bool
    let calendar: Calendar
    let onTap: () -> Void

    /// Total cell height. Tuned for: 28pt circle + 6pt dot row + paddings.
    /// Kept compact so a 6-row month grid clocks in at ≈300pt total
    /// (header + weekday header + 6 × cellHeight) — room for the
    /// day-detail list below.
    static let cellHeight: CGFloat = 44

    private static let circleSize: CGFloat = 30
    private static let dotSize: CGFloat = 5
    private static let dotSpacing: CGFloat = 2

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                ZStack {
                    backgroundTint
                    selectionRing
                    numeral
                }
                .frame(width: Self.circleSize, height: Self.circleSize)

                dotRow
                    .frame(height: Self.dotSize + 2)
            }
            .frame(maxWidth: .infinity, minHeight: Self.cellHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.32 : 1.0)
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Layers

    @ViewBuilder
    private var backgroundTint: some View {
        if let dayData, dayData.recordCount > 0, !isSelected {
            // Subtle warm tint — hint that this day has activity
            // without competing with the selection ring. Hidden when
            // selected because the brand-fill ring already conveys
            // "active state" louder.
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.08))
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private var selectionRing: some View {
        if isSelected {
            Circle()
                .fill(Color.app.brandPrimary)
        } else if isToday {
            // Today (not selected) — soft ring, not filled. Matches
            // Apple Calendar.app pattern of "today is special but
            // not loud".
            Circle()
                .stroke(Color.app.brandPrimary, lineWidth: 1.5)
        }
    }

    private var numeral: some View {
        Text(numeralText)
            .font(.system(size: 16, weight: isToday || isSelected ? .semibold : .regular, design: .rounded))
            .foregroundStyle(numeralColor)
            .monospacedDigit()
    }

    @ViewBuilder
    private var dotRow: some View {
        if let dayData, dayData.dotCount > 0 {
            HStack(spacing: Self.dotSpacing) {
                ForEach(0..<dayData.dotCount, id: \.self) { _ in
                    Circle()
                        .fill(dotColor(for: dayData))
                        .frame(width: Self.dotSize, height: Self.dotSize)
                }
                if dayData.hasOverflow {
                    Text("+")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(dotColor(for: dayData))
                        .padding(.leading, 1)
                }
            }
        } else {
            Color.clear
        }
    }

    // MARK: - Computed visuals

    private var numeralText: String {
        String(calendar.component(.day, from: date))
    }

    private var numeralColor: Color {
        if isSelected { return Color.app.textOnBrand }
        if isToday { return Color.app.brandPrimary }
        return Color.app.textPrimary
    }

    private func dotColor(for data: CalendarDayData) -> Color {
        // C55 polish v5 P2: always use the dominant drink type's
        // accent — including for the selected day. Earlier we
        // mapped selected → `textOnBrand` thinking the dots sat
        // *inside* the brand-fill ring; in fact the dot row is a
        // sibling of the ZStack (see `body`), rendered on the
        // cream tab background, where `textOnBrand` becomes
        // cream-on-cream and the dots vanish. Apple Calendar.app
        // doesn't recolour event dots on selection either —
        // selection is conveyed by the numeral pill, the dots
        // remain a stable "what kind of day was this".
        AppPalette.drinkColor(token: data.dominantDrinkTypeID ?? "")
    }

    private var accessibilityLabel: String {
        let dateString = Self.a11yDateFormatter.string(from: date)
        let count = dayData?.recordCount ?? 0
        if count == 0 {
            return dateString
        }
        let recordsKey = "charts.records.count \(count)"
        let recordsText = String(localized: String.LocalizationValue(stringLiteral: recordsKey))
        return "\(dateString), \(recordsText)"
    }

    private static let a11yDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter
    }()
}

// MARK: - Month/Year picker sheet

/// Two-wheel sheet for fast month/year jumps. Replacement for
/// `UICalendarView`'s native inline year/month picker.
///
/// Visual: two `Picker(.wheel)`s side-by-side — month on the left,
/// year on the right (matches Apple Calendar.app's inline picker
/// when you tap the month header on iPhone).
///
/// `onConfirm` fires only when the user taps "Done"; cancellation
/// dismisses without calling the closure (ChartsPeriodSheet's draft
/// pattern — no premature commits).
struct CalendarMonthYearPickerSheet: View {

    let initial: Date
    let calendar: Calendar
    let yearRange: ClosedRange<Int>
    let onConfirm: (Date) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedMonth: Int
    @State private var selectedYear: Int

    init(
        initial: Date,
        calendar: Calendar,
        yearRange: ClosedRange<Int>,
        onConfirm: @escaping (Date) -> Void
    ) {
        self.initial = initial
        self.calendar = calendar
        self.yearRange = yearRange
        self.onConfirm = onConfirm
        let components = calendar.dateComponents([.year, .month], from: initial)
        _selectedMonth = State(initialValue: components.month ?? 1)
        _selectedYear = State(initialValue: components.year ?? yearRange.lowerBound)
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                Picker("calendar.monthPicker.month", selection: $selectedMonth) {
                    ForEach(1...12, id: \.self) { month in
                        Text(monthSymbol(month: month)).tag(month)
                    }
                }
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity)

                Picker("calendar.monthPicker.year", selection: $selectedYear) {
                    ForEach(yearRange, id: \.self) { year in
                        Text(verbatim: String(year)).tag(year)
                    }
                }
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, AppSpacing.lg)
            // C55 polish v4 P6: no navigation title — the two
            // wheels speak for themselves, and Apple Calendar.app's
            // own inline year/month picker has no title either. We
            // keep `.navigationBarTitleDisplayMode(.inline)` only to
            // pin the toolbar items at compact height.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        confirm()
                    } label: {
                        Text("common.done").fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private func monthSymbol(month: Int) -> String {
        // Month index is 1-based; symbol array is 0-based.
        let symbols = calendar.standaloneMonthSymbols
        guard month >= 1, month <= symbols.count else { return "" }
        return symbols[month - 1]
    }

    private func confirm() {
        var components = DateComponents()
        components.year = selectedYear
        components.month = selectedMonth
        components.day = 1
        if let date = calendar.date(from: components) {
            onConfirm(date)
        }
        dismiss()
    }
}

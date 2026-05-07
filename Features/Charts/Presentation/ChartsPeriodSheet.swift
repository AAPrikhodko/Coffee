import SwiftUI

/// Bottom sheet for choosing the Charts period (C44, polish v2).
///
/// Single Form section with five rows — four semantic presets plus
/// a custom-range row that expands inline to two date-row buttons,
/// each of which can open its own `.graphical` `DatePicker`.
///
/// Why this shape (deferred commit)
/// --------------------------------
///
/// The previous polish lived-committed every change so the hero card
/// behind the sheet would update in real time. Manual smoke surfaced
/// four problems that pushed us to the explicit-confirm pattern:
///
/// 1. Users wanted to *try* a preset without instantly closing the
///    sheet (preset tap = dismiss felt overly committal).
/// 2. Tapping "Custom range" needed to *immediately* mark the row as
///    selected, even before any picker nudge — otherwise it was
///    unclear what "no preset highlighted, no custom highlighted"
///    meant.
/// 3. `.compact` `DatePicker` opens a popover that does **not**
///    auto-dismiss on date tap (Apple-stock behaviour); user wanted
///    the calendar to close as soon as a date is chosen.
/// 4. Re-opening the sheet on a custom range should not auto-expand
///    the disclosure — the subtitle already conveys the range.
///
/// The new contract:
///
/// - All edits stage in a local `draftPeriod` / `draftStart` /
///   `draftEnd`. Nothing flows to the parent until the user taps the
///   trailing checkmark in the toolbar.
/// - Toolbar leading X (and drag-to-dismiss) cancel without
///   committing — `onApply` is **not** invoked.
/// - Tapping a preset row updates the draft, moves the checkmark,
///   re-seeds custom-range pickers from that preset's interval, and
///   collapses any open calendar. Sheet stays open.
/// - Tapping the "Custom range" row toggles its disclosure and
///   immediately makes the draft `.custom(...)` (so the checkmark
///   moves on first tap, no need to nudge a picker).
/// - The two date rows are buttons. Tapping one expands a
///   `.graphical` `DatePicker` inline — only one calendar open at a
///   time. Tapping a date triggers `.onChange`, which collapses the
///   calendar and updates the draft `.custom(...)`.
///
/// All clamping logic stays in `ChartsPeriodSheetEngine` so the view
/// remains a thin shell.
struct ChartsPeriodSheet: View {

    // MARK: - Input

    let initialPeriod: ChartsPeriod
    let registeredAt: Date
    let now: Date
    let calendar: Calendar
    let onApply: (ChartsPeriod) -> Void

    // MARK: - Local state

    @Environment(\.dismiss) private var dismiss

    /// Currently staged period. Initialised from `initialPeriod`,
    /// flushed to the parent only when the user taps ✓.
    @State private var draftPeriod: ChartsPeriod

    /// Picker draft values. Pre-seeded from the initial period's
    /// interval (or the raw stored dates for `.custom`) and re-seeded
    /// every time a preset row is tapped, so tapping "Custom range"
    /// later always shows a sensible starting range.
    @State private var draftStart: Date
    @State private var draftEnd: Date

    /// Whether the Custom-range section is expanded. Starts collapsed
    /// regardless of whether `initialPeriod` is `.custom` — the
    /// subtitle already shows the range; opening the disclosure is
    /// the user's explicit "I want to edit dates" gesture.
    @State private var isCustomExpanded: Bool = false

    /// Which inline `.graphical` calendar (if any) is open. Only one
    /// at a time so the sheet's `.medium` detent stays comfortable.
    @State private var expandedField: CalendarField?

    enum CalendarField { case start, end }

    // MARK: - Init

    init(
        initialPeriod: ChartsPeriod,
        registeredAt: Date,
        now: Date = .now,
        calendar: Calendar = .current,
        onApply: @escaping (ChartsPeriod) -> Void
    ) {
        self.initialPeriod = initialPeriod
        self.registeredAt = registeredAt
        self.now = now
        self.calendar = calendar
        self.onApply = onApply

        let (s, e) = ChartsPeriodSheetEngine.initialDraftRange(
            for: initialPeriod,
            registeredAt: registeredAt,
            now: now,
            calendar: calendar
        )
        _draftPeriod = State(initialValue: initialPeriod)
        _draftStart = State(initialValue: s)
        _draftEnd = State(initialValue: e)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(ChartsPeriod.allPresets, id: \.self) { presetRow($0) }
                    customRowHeader
                    if isCustomExpanded {
                        startDateRow
                        if expandedField == .start {
                            startDatePicker
                        }
                        endDateRow
                        if expandedField == .end {
                            endDatePicker
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.app.backgroundSecondary)
            .contentMargins(.top, AppSpacing.xs, for: .scrollContent)
            .navigationTitle("charts.period.sheet.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { closeButton }
                ToolbarItem(placement: .topBarTrailing) { applyButton }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Toolbar buttons

    @ViewBuilder
    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(app: .close)
                .imageScale(.medium)
                .foregroundStyle(Color.app.textSecondary)
        }
        .accessibilityLabel("charts.period.sheet.close")
    }

    @ViewBuilder
    private var applyButton: some View {
        Button {
            onApply(draftPeriod)
            dismiss()
        } label: {
            Image(app: .checkmark)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.app.brandPrimary)
        }
        .accessibilityLabel("charts.period.sheet.apply")
    }

    // MARK: - Preset row

    @ViewBuilder
    private func presetRow(_ preset: ChartsPeriod) -> some View {
        Button {
            draftPeriod = preset
            // Re-seed the custom pickers so that if the user later
            // taps "Custom range" the starting range mirrors the
            // preset they were just looking at.
            let (s, e) = ChartsPeriodSheetEngine.initialDraftRange(
                for: preset,
                registeredAt: registeredAt,
                now: now,
                calendar: calendar
            )
            draftStart = s
            draftEnd = e
            isCustomExpanded = false
            expandedField = nil
        } label: {
            HStack {
                Text(presetTitleKey(for: preset))
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if draftPeriod == preset {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                        .accessibilityLabel("charts.period.sheet.active")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Custom row

    @ViewBuilder
    private var customRowHeader: some View {
        Button {
            if isCustomExpanded {
                isCustomExpanded = false
                expandedField = nil
            } else {
                isCustomExpanded = true
                // Tapping the row makes the draft `.custom(...)`
                // immediately, even before the user nudges any
                // picker — the checkmark moves on first tap.
                draftPeriod = ChartsPeriodSheetEngine.makeCustomPeriod(
                    start: draftStart,
                    end: draftEnd,
                    registeredAt: registeredAt,
                    now: now
                )
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text("charts.period.sheet.custom.row")
                        .foregroundStyle(Color.app.textPrimary)
                    customSubtitle
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                }
                Spacer()
                if !draftPeriod.isPreset {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                        .accessibilityLabel("charts.period.sheet.active")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var customSubtitle: some View {
        // Always reflects the *current* draft start/end as a custom
        // period — so when draft is a preset, the subtitle is the
        // preview of what tapping Custom would land on; when draft is
        // already custom, it's the active selection. Single source of
        // truth → no risk of stale text.
        let preview = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: draftStart,
            end: draftEnd,
            registeredAt: registeredAt,
            now: now
        )
        switch preview.chipPresentation(
            now: now,
            registeredAt: registeredAt,
            calendar: calendar
        ) {
        case .literal(let value):
            Text(value).monospacedDigit()
        case .localizedKey(let key):
            Text(LocalizedStringKey(key))
        }
    }

    // MARK: - Date rows + inline pickers

    @ViewBuilder
    private var startDateRow: some View {
        Button {
            expandedField = (expandedField == .start) ? nil : .start
        } label: {
            HStack {
                Text("charts.period.sheet.custom.startDate")
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                Text(formattedDate(draftStart))
                    .foregroundStyle(
                        expandedField == .start
                            ? Color.app.brandPrimary
                            : Color.app.textSecondary
                    )
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var startDatePicker: some View {
        DatePicker(
            "",
            selection: $draftStart,
            in: ChartsPeriodSheetEngine.startBounds(
                draftEnd: draftEnd,
                registeredAt: registeredAt,
                now: now
            ),
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .onChange(of: draftStart) { _, _ in
            // Collapse the calendar as soon as the user picks a
            // date — `.compact` style won't do this natively, hence
            // the inline-`.graphical` workaround.
            expandedField = nil
            draftPeriod = ChartsPeriodSheetEngine.makeCustomPeriod(
                start: draftStart,
                end: draftEnd,
                registeredAt: registeredAt,
                now: now
            )
        }
    }

    @ViewBuilder
    private var endDateRow: some View {
        Button {
            expandedField = (expandedField == .end) ? nil : .end
        } label: {
            HStack {
                Text("charts.period.sheet.custom.endDate")
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                Text(formattedDate(draftEnd))
                    .foregroundStyle(
                        expandedField == .end
                            ? Color.app.brandPrimary
                            : Color.app.textSecondary
                    )
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var endDatePicker: some View {
        DatePicker(
            "",
            selection: $draftEnd,
            in: ChartsPeriodSheetEngine.endBounds(
                draftStart: draftStart,
                registeredAt: registeredAt,
                now: now
            ),
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .onChange(of: draftEnd) { _, _ in
            expandedField = nil
            draftPeriod = ChartsPeriodSheetEngine.makeCustomPeriod(
                start: draftStart,
                end: draftEnd,
                registeredAt: registeredAt,
                now: now
            )
        }
    }

    // MARK: - Helpers

    private func presetTitleKey(for preset: ChartsPeriod) -> LocalizedStringKey {
        switch preset {
        case .thisWeek:  return "charts.period.thisWeek"
        case .thisMonth: return "charts.period.thisMonth"
        case .thisYear:  return "charts.period.thisYear"
        case .allTime:   return "charts.period.allTime"
        case .custom:    return "" // unreachable: allPresets has no .custom
        }
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .day(.defaultDigits)
                .month(.abbreviated)
                .year(.defaultDigits)
        )
    }
}

#Preview("ChartsPeriodSheet — preset initial") {
    ChartsPeriodSheet(
        initialPeriod: .thisMonth,
        registeredAt: Date.now.addingTimeInterval(-3600 * 24 * 365),
        now: .now,
        onApply: { _ in }
    )
}

#Preview("ChartsPeriodSheet — custom initial") {
    ChartsPeriodSheet(
        initialPeriod: .custom(
            start: Date.now.addingTimeInterval(-3600 * 24 * 30),
            end: Date.now.addingTimeInterval(-3600 * 24 * 5)
        ),
        registeredAt: Date.now.addingTimeInterval(-3600 * 24 * 365),
        now: .now,
        onApply: { _ in }
    )
}

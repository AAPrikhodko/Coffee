import SwiftUI

/// Bottom sheet for choosing the Charts period (C44, polished).
///
/// Single-section list with five rows — four semantic presets plus
/// a `DisclosureGroup`-style "Custom range" row that expands inline
/// to reveal two compact `DatePicker`s.
///
/// Why this shape
/// --------------
///
/// The first cut split presets and custom into two sections with an
/// explicit "Apply custom range" CTA at the bottom. Manual smoke
/// surfaced four problems:
///
/// 1. Custom-active state was invisible — none of the four preset
///    rows had a checkmark, and the custom section below didn't
///    look "selected".
/// 2. The big primary CTA implied a mandatory commit step.
/// 3. The sheet's `.medium` detent cut off the CTA.
///
/// Apple-native picker pattern (Settings → Display, Photos → Sort By,
/// Reminders → Show Completed) puts every option in one list with
/// consistent checkmark semantics. Date-range pickers (Reminders due
/// date, Calendar event time, Health date filter) **commit live** —
/// every nudge of the picker is the commit, no Apply moment. So we:
///
/// - Drop the section split. One list, five rows.
/// - Custom row uses `DisclosureGroup` so the chevron rotates and the
///   custom-section is visually attached to its trigger.
/// - Active period (preset or custom) gets the trailing checkmark.
/// - Picker `.onChange` commits live via `setPeriod(...)`. Sheet stays
///   open so the user can iterate; they see the chart hero card up
///   above the sheet (in `.medium` detent) updating in real time.
/// - Drag-to-dismiss / X simply closes the sheet — whatever was last
///   committed stays applied.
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

    // MARK: - State

    @Environment(\.dismiss) private var dismiss

    /// Local draft used by the two `DatePicker`s. Seeded from the
    /// initial period (preset → resolved interval; custom → raw
    /// stored dates) so re-opening the sheet on a custom range
    /// shows the user's last pick.
    @State private var draftStart: Date
    @State private var draftEnd: Date

    /// Whether the Custom row is expanded. Defaults to `true` when
    /// the sheet opens on `.custom` so the user immediately sees
    /// what's currently active; `false` for presets so they don't
    /// have to dismiss the disclosure manually.
    @State private var isCustomExpanded: Bool

    /// Tracks the active period as the user interacts with the
    /// sheet. Shadows `initialPeriod` for checkmark rendering after
    /// live commits — `initialPeriod` is the *prop*, this is the
    /// *current* state including any committed edits.
    @State private var activePeriod: ChartsPeriod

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
        _draftStart = State(initialValue: s)
        _draftEnd = State(initialValue: e)
        _activePeriod = State(initialValue: initialPeriod)
        _isCustomExpanded = State(initialValue: !initialPeriod.isPreset)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(ChartsPeriod.allPresets, id: \.self) { preset in
                        presetRow(preset)
                    }
                    customRow
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.app.backgroundSecondary)
            .navigationTitle("charts.period.sheet.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(app: .close)
                            .imageScale(.medium)
                            .foregroundStyle(Color.app.textSecondary)
                            .accessibilityLabel("charts.period.sheet.close")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Preset row

    @ViewBuilder
    private func presetRow(_ preset: ChartsPeriod) -> some View {
        Button {
            activePeriod = preset
            onApply(preset)
            dismiss()
        } label: {
            HStack {
                Text(presetTitleKey(for: preset))
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if activePeriod == preset {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                        .accessibilityLabel("charts.period.sheet.active")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Custom row (DisclosureGroup)

    @ViewBuilder
    private var customRow: some View {
        DisclosureGroup(isExpanded: $isCustomExpanded) {
            DatePicker(
                "charts.period.sheet.custom.startDate",
                selection: $draftStart,
                in: ChartsPeriodSheetEngine.startBounds(
                    draftEnd: draftEnd,
                    registeredAt: registeredAt,
                    now: now
                ),
                displayedComponents: .date
            )
            .onChange(of: draftStart) { _, _ in commitCustomLive() }

            DatePicker(
                "charts.period.sheet.custom.endDate",
                selection: $draftEnd,
                in: ChartsPeriodSheetEngine.endBounds(
                    draftStart: draftStart,
                    registeredAt: registeredAt,
                    now: now
                ),
                displayedComponents: .date
            )
            .onChange(of: draftEnd) { _, _ in commitCustomLive() }
        } label: {
            customRowLabel
        }
    }

    @ViewBuilder
    private var customRowLabel: some View {
        HStack {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text("charts.period.sheet.custom.row")
                    .foregroundStyle(Color.app.textPrimary)
                customSubtitle
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
            Spacer()
            if !activePeriod.isPreset {
                Image(app: .checkmark)
                    .foregroundStyle(Color.app.brandPrimary)
                    .accessibilityLabel("charts.period.sheet.active")
            }
        }
    }

    @ViewBuilder
    private var customSubtitle: some View {
        // When custom is the active period, show the formatted range
        // (re-uses the same chip presentation logic as the period
        // header so users see consistent strings everywhere).
        // Otherwise show a discrete prompt.
        switch activePeriod.chipPresentation(now: now, registeredAt: registeredAt, calendar: calendar) {
        case .literal(let value) where !activePeriod.isPreset:
            Text(value)
                .monospacedDigit()
        default:
            Text("charts.period.sheet.custom.subtitle.placeholder")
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

    /// Live-commits the current draft as a `.custom` period and
    /// updates the local active marker so the checkmark moves to
    /// the Custom row immediately. Does **not** dismiss — sheet
    /// stays open so the user can keep iterating.
    private func commitCustomLive() {
        let period = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: draftStart,
            end: draftEnd,
            registeredAt: registeredAt,
            now: now
        )
        activePeriod = period
        onApply(period)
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

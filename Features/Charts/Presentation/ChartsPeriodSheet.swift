import SwiftUI

/// Bottom sheet for choosing the Charts period (C44, polish v4).
///
/// Layout: a single grouped Section with five preset rows (four
/// semantic presets + a "Custom range" trigger). When the trigger
/// is expanded, two `.compact` `DatePicker` rows render *inside the
/// same Section* directly under it, with their content indented by
/// ~16pt to read as nested children of the Custom row. The whole
/// sheet uses a single `.fraction(0.7)` detent — about 70% of the
/// screen, enough to fit the expanded form without ever requiring
/// the user to drag up.
///
/// Why this shape (deferred commit)
/// --------------------------------
///
/// Edits stage in `draftPeriod` / `draftStart` / `draftEnd`. The
/// parent receives the value only when the user taps ✓ in the
/// trailing toolbar slot. X (leading) and drag-to-dismiss cancel
/// without invoking `onApply`. This matches iOS Calendar's add-event
/// pattern and keeps the contract obvious: nothing changes on the
/// chart until the user explicitly confirms.
///
/// Subtitle reservation
/// --------------------
///
/// Each preset row reserves a single footnote-height slot under the
/// title. When the row is the active draft, the slot shows the
/// formatted interval ("27 Apr - 3 May" for `.thisWeek`, "May" for
/// `.thisMonth` if it spans the whole current month, …); otherwise
/// the slot is rendered with `.opacity(0)` so layout never jumps as
/// the checkmark moves around. The Custom row's slot is always
/// visible — either the formatted custom range (when active) or a
/// "tap to choose dates" placeholder (when inactive) — which gives
/// the user something to read both as preview and as call-to-action.
///
/// Why the date pickers nest inside the same `Section`
/// ---------------------------------------------------
///
/// Splitting them off into a separate Section visually broke the
/// "child of Custom row" relationship — they ended up looking like
/// a standalone block. Keeping them in the same Section, with
/// `.listRowInsets` bumping the leading inset by ~16pt, gives the
/// proper iOS-native nested-row look (Apple Settings → General →
/// Date & Time uses this exact pattern). The Section's rounded
/// corners stay continuous; the standard divider auto-clips to the
/// new leading inset, signalling the indent.
///
/// Why `.compact` not `.graphical`
/// -------------------------------
///
/// `.compact` opens its calendar in a popover above the row instead
/// of pushing the form down by ~280pt. The popover does *not*
/// auto-dismiss on date tap (Apple-stock behaviour we cannot
/// override), but the cost is just one extra tap; the win is
/// keeping the whole sheet inside `.medium` detent.
///
/// All clamping logic stays in `ChartsPeriodSheetEngine`.
struct ChartsPeriodSheet: View {

    // MARK: - Input

    let initialPeriod: ChartsPeriod
    let registeredAt: Date
    let now: Date
    let calendar: Calendar
    let onApply: (ChartsPeriod) -> Void

    // MARK: - Local state

    @Environment(\.dismiss) private var dismiss

    @State private var draftPeriod: ChartsPeriod
    @State private var draftStart: Date
    @State private var draftEnd: Date

    /// Collapsed by default — even on a `.custom` initial period.
    /// The Custom row's subtitle already shows the active range, so
    /// auto-expanding the picker section would just take space the
    /// user didn't ask for.
    @State private var isCustomExpanded: Bool = false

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
                Group {
                    Section {
                        ForEach(ChartsPeriod.allPresets, id: \.self) { presetRow($0) }
                        customRowHeader
                        if isCustomExpanded {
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
                            .listRowInsets(nestedDateRowInsets)
                            .onChange(of: draftStart) { _, _ in recomputeDraft() }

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
                            .listRowInsets(nestedDateRowInsets)
                            .onChange(of: draftEnd) { _, _ in recomputeDraft() }
                        }
                    }
                }
                // Warm card rows in dark mode (2026-12-15, "Espresso").
                .listRowBackground(Color.app.surfaceRaised)
            }
            .scrollContentBackground(.hidden)
            .background(Color.app.sheetBackgroundSecondary)
            .contentMargins(.top, AppSpacing.xs, for: .scrollContent)
            .navigationTitle("charts.period.sheet.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { closeButton }
                ToolbarItem(placement: .topBarTrailing) { applyButton }
            }
        }
        .presentationDetents([.fraction(0.7)])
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

    // MARK: - Preset rows

    @ViewBuilder
    private func presetRow(_ preset: ChartsPeriod) -> some View {
        Button {
            draftPeriod = preset
            // Re-seed the custom pickers so a subsequent tap on
            // "Custom range" starts from the preset the user was
            // just looking at.
            let (s, e) = ChartsPeriodSheetEngine.initialDraftRange(
                for: preset,
                registeredAt: registeredAt,
                now: now,
                calendar: calendar
            )
            draftStart = s
            draftEnd = e
            isCustomExpanded = false
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(presetTitleKey(for: preset))
                        .foregroundStyle(Color.app.textPrimary)
                    rangeSubtitle(for: preset)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .opacity(draftPeriod == preset ? 1 : 0)
                        .accessibilityHidden(draftPeriod != preset)
                }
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
        .animation(.snappy(duration: 0.18), value: draftPeriod)
    }

    /// Subtitle for a preset row: re-uses `chipPresentation` of the
    /// preset's resolved interval (converted to `.custom`) so the
    /// formatting matches the period-nav header.
    @ViewBuilder
    private func rangeSubtitle(for period: ChartsPeriod) -> some View {
        let interval = period.interval(
            now: now,
            registeredAt: registeredAt,
            calendar: calendar
        )
        let asCustom = ChartsPeriod.custom(start: interval.start, end: interval.end)
        switch asCustom.chipPresentation(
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

    // MARK: - Custom row

    @ViewBuilder
    private var customRowHeader: some View {
        Button {
            if isCustomExpanded {
                isCustomExpanded = false
            } else {
                isCustomExpanded = true
                // Tapping the row makes the draft `.custom(...)`
                // immediately, even before the user nudges any
                // picker — the checkmark moves on first tap.
                recomputeDraft()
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
        .animation(.snappy(duration: 0.18), value: draftPeriod)
    }

    @ViewBuilder
    private var customSubtitle: some View {
        if !draftPeriod.isPreset {
            // Active custom — show the formatted range built from
            // the live draft dates so it tracks picker edits in
            // real time (within the sheet only — parent doesn't
            // see the value until ✓).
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
        } else {
            Text("charts.period.sheet.custom.placeholder")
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

    private func recomputeDraft() {
        draftPeriod = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: draftStart,
            end: draftEnd,
            registeredAt: registeredAt,
            now: now
        )
    }

    /// Edge insets for the nested Start/End date rows. Bumps leading
    /// by `AppSpacing.lg` (16pt) over Apple's default insetGrouped
    /// row leading (~20pt) so the labels sit ~36pt from the row's
    /// left edge — matching Apple Settings nested-row indent. Top /
    /// bottom / trailing keep the system default so the rows feel
    /// the same height as preset rows.
    private var nestedDateRowInsets: EdgeInsets {
        EdgeInsets(top: 11, leading: 36, bottom: 11, trailing: 20)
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

import SwiftUI

/// Bottom sheet for choosing the Charts period (C44).
///
/// Two surfaces in one sheet:
///
/// 1. **Quick options** — `Form`-style row list of the four semantic
///    presets (`thisWeek / thisMonth / thisYear / allTime`). Tapping
///    a row applies it instantly and dismisses the sheet (matches
///    Apple Photos "Smart Album" / Settings "Appearance" pickers).
///    The currently-active preset gets a trailing checkmark.
///
/// 2. **Custom range** — two `.compact` `DatePicker`s. They expand
///    inline to a graphical calendar on tap (the iOS Calendar event
///    editor pattern). Bounds are computed by `ChartsPeriodSheetEngine`
///    so neither picker can drift below `registeredAt` or above
///    `now`. An explicit "Apply custom range" CTA below commits —
///    custom is non-instant because the user typically nudges both
///    edges before being ready.
///
/// All date arithmetic, clamping, and dirty-state detection is in
/// `ChartsPeriodSheetEngine` so the sheet stays a thin binding-and-
/// layout shell.
struct ChartsPeriodSheet: View {

    // MARK: - Input

    let initialPeriod: ChartsPeriod
    let registeredAt: Date
    let now: Date
    let calendar: Calendar
    let onApply: (ChartsPeriod) -> Void

    // MARK: - State

    @Environment(\.dismiss) private var dismiss

    @State private var draftStart: Date
    @State private var draftEnd: Date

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
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Form {
                presetSection
                customSection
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

    // MARK: - Preset section

    @ViewBuilder
    private var presetSection: some View {
        Section {
            ForEach(ChartsPeriod.allPresets, id: \.self) { preset in
                presetRow(preset)
            }
        } header: {
            Text("charts.period.sheet.preset.section")
        }
    }

    @ViewBuilder
    private func presetRow(_ preset: ChartsPeriod) -> some View {
        Button {
            onApply(preset)
            dismiss()
        } label: {
            HStack {
                Text(presetTitleKey(for: preset))
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if preset == initialPeriod {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                        .accessibilityLabel("charts.period.sheet.active")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Custom section

    @ViewBuilder
    private var customSection: some View {
        Section {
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

            applyCTA
        } header: {
            Text("charts.period.sheet.custom.section")
        } footer: {
            // Quiet hint: explains why the CTA might be disabled.
            // SwiftUI Form footers are exactly the right surface for
            // this — small, gray, doesn't compete with primary content.
            if !isDirty && initialPeriod.isPreset == false {
                Text("charts.period.sheet.custom.unchanged")
            }
        }
    }

    @ViewBuilder
    private var applyCTA: some View {
        AppButton(
            "charts.period.sheet.applyCustom",
            variant: .primary,
            size: .medium,
            action: applyCustom
        )
        .disabled(!isDirty)
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowInsets(
            EdgeInsets(
                top: AppSpacing.sm,
                leading: 0,
                bottom: AppSpacing.sm,
                trailing: 0
            )
        )
    }

    // MARK: - Derived

    private var isDirty: Bool {
        ChartsPeriodSheetEngine.isCustomDirty(
            draftStart: draftStart,
            draftEnd: draftEnd,
            initialPeriod: initialPeriod,
            registeredAt: registeredAt,
            now: now,
            calendar: calendar
        )
    }

    private func presetTitleKey(for preset: ChartsPeriod) -> LocalizedStringKey {
        switch preset {
        case .thisWeek:  return "charts.period.thisWeek"
        case .thisMonth: return "charts.period.thisMonth"
        case .thisYear:  return "charts.period.thisYear"
        case .allTime:   return "charts.period.allTime"
        case .custom:    return "" // unreachable: allPresets has no .custom
        }
    }

    // MARK: - Actions

    private func applyCustom() {
        let period = ChartsPeriodSheetEngine.makeCustomPeriod(
            start: draftStart,
            end: draftEnd,
            registeredAt: registeredAt,
            now: now
        )
        onApply(period)
        dismiss()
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

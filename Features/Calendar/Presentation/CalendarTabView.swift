import SwiftUI

/// Top-level Calendar tab (C54 + C55).
///
/// Layout, top-down:
///
/// 1. **Native month grid** (`CalendarMonthGridView`, C54) — fixed
///    height so the layout doesn't reflow when the user pages
///    between months.
/// 2. **Day-detail header** — date title + plural-aware record
///    count, when a day is selected.
/// 3. **Day-detail body** — newest-first `List` of `ChartsRecordRow`
///    with `.swipeActions(.trailing)` Delete (confirm alert), or a
///    friendly `EmptyState` when the day has no records.
/// 4. **Sticky bottom CTA** — "Add coffee" pill that presents
///    `AddRecordView` with `prefilledDate = selectedDay ?? today`.
///    Pattern matches the Home tab's primary CTA so the affordance
///    feels consistent across tabs.
///
/// Why two surfaces in one screen
/// ------------------------------
///
/// Apple Calendar.app uses the same shape: month grid up top, day
/// agenda below, sticky New Event button at the bottom. We follow
/// that template because (a) it's the canonical iOS pattern users
/// already know and (b) the alternative — a sheet for the day list
/// — would force the user to dismiss + re-tap a day to read
/// adjacent days, which they often want to compare ("did I drink
/// less last Tuesday than this Tuesday?").
struct CalendarTabView: View {

    @Bindable var viewModel: CalendarTabViewModel
    let appCatalogs: AppCatalogs
    /// C55: AddRecord factory wired in `RootView`. Closure form
    /// (rather than a tuple of `services + makeAddRecordViewModel`)
    /// keeps this view's surface narrow — it knows it can ask for
    /// "an AddRecord VM with this date pre-filled" and nothing
    /// else.
    let makeAddRecordViewModel: @MainActor (Date) -> AddRecordViewModel

    /// Pending deletion candidate. Set when the user swipes a row
    /// and taps Delete; opens the confirm alert. Cleared on
    /// confirm or cancel. Same pattern as `RecordsSheet` (C49).
    @State private var recordPendingDeletion: Record?

    /// Drives the Add-Record sheet. `.sheet(item:)` binds to a
    /// non-nil VM, so we never present a sheet without an
    /// initialised draft. Built lazily via
    /// `makeAddRecordViewModel(date)` so the `prefilledDate` is
    /// captured at tap-time, not at view-construction time.
    @State private var addRecordViewModel: AddRecordViewModel?

    var body: some View {
        NavigationStack {
            VStack(spacing: AppSpacing.lg) {
                grid
                daySection
            }
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("tab.calendar.title")
            .toolbar(.visible, for: .navigationBar)
            .overlay(alignment: .bottom) { addCoffeeCTA }
            .task { await viewModel.start() }
            .alert(
                // Reused from C49 — copy is generic ("Delete this
                // record?"). If the surface-specific wording diverges
                // later we'll fork into `calendar.records.delete.*`
                // and `charts.records.delete.*`.
                "charts.records.delete.confirm.title",
                isPresented: deleteAlertBinding,
                presenting: recordPendingDeletion
            ) { record in
                Button("common.delete", role: .destructive) {
                    Task { await viewModel.deleteRecord(record) }
                    recordPendingDeletion = nil
                }
                Button("common.cancel", role: .cancel) {
                    recordPendingDeletion = nil
                }
            } message: { _ in
                Text("charts.records.delete.confirm.message")
            }
            .sheet(item: $addRecordViewModel) { vm in
                AddRecordView(viewModel: vm)
            }
        }
    }

    // MARK: - Grid

    private var grid: some View {
        // Fixed 300pt frame (C55 polish v2). `sizeThatFits` was
        // tried in v1 but `UICalendarView` doesn't honour the
        // `.fittingSizeLevel` priority — it reports its preferred
        // (large) intrinsic height regardless, so the grid puffed
        // up to fill whatever space the VStack offered (~600pt
        // observed on iPhone 17). 300pt = ~30pt weekday header +
        // 6 rows × ~45pt; at this height UICalendarView is forced
        // to compact its row spacing, eliminating the oversized
        // numeral↔dot vertical gaps. 5-week months get a touch
        // more breathing room; accepted tradeoff.
        CalendarMonthGridView(viewModel: viewModel)
            .frame(height: 300)
            .padding(.horizontal, AppSpacing.md)
    }

    // MARK: - Day section

    @ViewBuilder
    private var daySection: some View {
        if let day = viewModel.selectedDay {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                dayHeader(date: day)
                dayBody(date: day)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            // No day selected — `selectDay` toggle from C53 reaches
            // this branch when the user taps the currently selected
            // day. We fill the space rather than collapse so the
            // grid doesn't jump-resize on toggle.
            Spacer()
        }
    }

    private func dayHeader(date: Date) -> some View {
        let count = viewModel.recordsForSelectedDay().count
        return HStack(alignment: .firstTextBaseline) {
            Text(Self.dayHeaderFormatter.string(from: date))
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)
            Spacer()
            if count > 0 {
                Text("charts.records.count \(count)")
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, AppSpacing.lg)
    }

    @ViewBuilder
    private func dayBody(date: Date) -> some View {
        let records = viewModel.recordsForSelectedDay()
        if records.isEmpty {
            // Friendly empty-state — no need for an inline CTA, the
            // sticky "Add coffee" bottom button is already visible
            // and pre-fills the date the user just tapped.
            EmptyState(
                "calendar.dayDetail.empty.title",
                description: "calendar.dayDetail.empty.description",
                icon: .coffee
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, ctaSafeAreaPadding)
        } else {
            // `List` for two reasons: (a) `.swipeActions` only works
            // inside a `List` / `Form`, and (b) it gives us a free
            // scroll for long days without nesting another scroll
            // view inside an outer `ScrollView`.
            List {
                Section {
                    ForEach(records) { record in
                        ChartsRecordRow(
                            record: record,
                            catalogs: appCatalogs,
                            customDrinkTypes: viewModel.customDrinkTypes
                        )
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                recordPendingDeletion = record
                            } label: {
                                Label("common.delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            // Bottom inset so the sticky CTA never overlaps the
            // last row when the list is fully scrolled. Matches the
            // bottom padding the CTA itself uses.
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: ctaSafeAreaPadding)
            }
        }
    }

    // MARK: - Sticky CTA

    /// Distance from the screen-bottom edge where the CTA pill
    /// renders. Lists / EmptyState push their own bottom padding
    /// to this value so content never disappears under the button.
    private var ctaSafeAreaPadding: CGFloat { 88 }

    private var addCoffeeCTA: some View {
        AppButton.primary(
            "calendar.action.addCoffee",
            size: .large,
            leadingIcon: .add
        ) {
            presentAddRecord()
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.bottom, AppSpacing.lg)
        .accessibilityIdentifier("calendar.addCoffee")
    }

    // MARK: - Actions

    /// Pre-fills the AddRecord draft with the day the user is
    /// looking at, falling back to "now" when in month-overview
    /// mode (no day selected). Time-of-day defaults to "now"
    /// inside `AddRecordViewModel.seeded(...)` even when only the
    /// date component is pinned, which feels right: "I'm logging
    /// the coffee I'm having now, just on this past day".
    @MainActor
    private func presentAddRecord() {
        let prefilledDate = viewModel.selectedDay ?? viewModel.now()
        addRecordViewModel = makeAddRecordViewModel(prefilledDate)
    }

    // MARK: - Helpers

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { recordPendingDeletion != nil },
            set: { isPresented in
                if !isPresented { recordPendingDeletion = nil }
            }
        )
    }

    /// Cached as a static so the formatter isn't rebuilt on every
    /// body — the legacy `CalendarDayView` from `ce50ddc` did this
    /// in `body` and showed up as a hot spot in scroll-time
    /// profiles (recorded in the Phase 5 kickoff "Уроки из legacy").
    private static let dayHeaderFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter
    }()
}

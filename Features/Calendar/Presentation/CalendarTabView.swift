import SwiftUI

/// Top-level Calendar tab (C54 + C55 + polish v3 = revert D17).
///
/// Layout, top-down:
///
/// 1. **Custom SwiftUI month grid** (`CalendarMonthGrid`, polish
///    v3) — sized by its content, not pinned to a `.frame(height:)`.
///    Replaced the C54 `UICalendarView`-bridge after three failed
///    attempts to tame its preferred-size behaviour and decoration
///    layout glitches. Visual still mirrors Apple Calendar.app.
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

    /// C101b: opens the AddRecord form in edit mode for a record the
    /// user is looking at. Optional so previews can render without an
    /// AddRecord dependency graph.
    let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?

    /// Pending deletion candidate. Set when the user swipes a row
    /// and taps Delete; opens the confirm alert. Cleared on
    /// confirm or cancel. Same pattern as `RecordsSheet` (C49).
    @State private var recordPendingDeletion: Record?

    /// Record whose detail sheet is open (C101a).
    @State private var recordForDetail: Record?

    /// Drives the Add-Record sheet. `.sheet(item:)` binds to a
    /// non-nil VM, so we never present a sheet without an
    /// initialised draft. Built lazily via
    /// `makeAddRecordViewModel(date)` so the `prefilledDate` is
    /// captured at tap-time, not at view-construction time.
    @State private var addRecordViewModel: AddRecordViewModel?

    var body: some View {
        NavigationStack {
            VStack(spacing: AppSpacing.sm) {
                grid
                daySection
            }
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("tab.calendar.title")
            // C55 polish v4 P3: inline title (consistency with Home
            // and Charts). Default `.large` was binding to a
            // non-existent outer `ScrollView`, which caused
            // pull-down on the inner List to drag the title and
            // misalign the static grid above. `.inline` keeps the
            // title in the navbar where it belongs and removes
            // every connection to scroll offset.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .safeAreaInset(edge: .bottom) {
                // C55 polish v4 P1: CTA via `.safeAreaInset(.bottom)`
                // instead of `.overlay(.bottom)`. SwiftUI now treats
                // the button's height as part of the safe area, so
                // every child (List, EmptyState, grid) is
                // automatically pushed up clear of it — no more
                // hand-rolled `padding(.bottom, 88)` and
                // `safeAreaInset` workarounds inside `dayBody`.
                addCoffeeCTA
            }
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
            .sheet(item: $recordForDetail) { record in
                RecordDetailSheet(
                    record: record,
                    catalogs: appCatalogs,
                    customDrinkTypes: viewModel.customDrinkTypes,
                    customDrinkSizes: viewModel.customDrinkSizes,
                    makeEditViewModel: makeEditRecord
                )
            }
        }
    }

    // MARK: - Grid

    private var grid: some View {
        // C55 polish v3: custom SwiftUI grid sized by its content
        // (no `.frame(height:)` needed). 6×7 LazyVGrid layout sums
        // to ≈300pt (≈40pt month header + ≈25pt weekday header +
        // 6 × ≈44pt cells), independent of `displayedMonth` so
        // navigating between months doesn't reflow the day list
        // below.
        CalendarMonthGrid(viewModel: viewModel)
    }

    // MARK: - Day section

    @ViewBuilder
    private var daySection: some View {
        if let day = viewModel.selectedDay {
            // C55 polish v5.4: bumped `xs` (4pt) → `sm` (8pt). 4pt
            // visually merged the dayHeader baseline with the first
            // record's text; 8pt restores a clear breathing line
            // between the date title and the list while still
            // staying tight relative to the inset-card chrome
            // beneath.
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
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
        // C55 polish v5.2 P1 (final-final): always render the same
        // List — empty-state moves into an `.overlay`.
        //
        // - polish v5.1 unified the container by stuffing EmptyState
        //   as a row inside the List. That fixed the device-only
        //   CTA jitter, but EmptyState was inside scroll content,
        //   so its 320pt minHeight let it be dragged under the
        //   header / under the bottom CTA. We need it stationary.
        // - polish v5.2 keeps the List as a stable
        //   geometry-anchor (so the safe-area CTA still doesn't
        //   bounce) and lifts EmptyState out of scrollable content
        //   into a non-scrollable `.overlay` of the List itself.
        //   The overlay sits on the visible viewport and centers
        //   independently of any drag.
        //
        // When `records.isEmpty`, the List has zero rows — its
        // visible canvas is a quiet cream background, the overlay
        // shows the friendly EmptyState centered in the same
        // canvas, and the CTA below stays put because the parent
        // VStack height is still defined by the List.
        List {
            Group {
                Section {
                    ForEach(records) { record in
                        Button {
                            recordForDetail = record
                        } label: {
                            ChartsRecordRow(
                                record: record,
                                catalogs: appCatalogs,
                                customDrinkTypes: viewModel.customDrinkTypes,
                                customDrinkSizes: viewModel.customDrinkSizes
                            )
                        }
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
            // Warm card rows in dark mode (2026-12-15, "Espresso").
            .listRowBackground(Color.app.surfaceRaised)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(0)
        // Zero out any top scroll-content margin that the
        // List's underlying UICollectionView still inherits on
        // device (helps tighten the header → first-row gap).
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .overlay {
            if records.isEmpty {
                ZStack {
                    // Cover the empty List background — even with
                    // scrollContentBackground(.hidden) the empty
                    // canvas can briefly flash the ListBackground
                    // when reloading. Painting cream guarantees
                    // EmptyState reads on the same surface as the
                    // rest of the tab.
                    Color.app.background
                    EmptyState(
                        "calendar.dayDetail.empty.title",
                        icon: .coffee
                    )
                }
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Sticky CTA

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

    // MARK: - Toolbar (P5)

    /// "Today" jump button — Apple Calendar.app pattern. Disabled
    /// when already on (now-month, today) so the affordance dims
    /// out instead of being a no-op tap.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                viewModel.goToToday()
                let generator = UIImpactFeedbackGenerator(style: .light)
                generator.impactOccurred()
            } label: {
                Text("calendar.action.today")
                    .fontWeight(.semibold)
            }
            .disabled(!viewModel.canGoToToday)
            .accessibilityIdentifier("calendar.today")
        }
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

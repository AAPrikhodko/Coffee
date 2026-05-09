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
            // and pre-fills the date the user just tapped. No
            // bottom padding here: the parent's `safeAreaInset`
            // (P1) already accounts for the CTA's footprint.
            EmptyState(
                "calendar.dayDetail.empty.title",
                description: "calendar.dayDetail.empty.description",
                icon: .coffee
            )
        } else {
            // `List` for two reasons: (a) `.swipeActions` only works
            // inside a `List` / `Form`, and (b) it gives us a free
            // scroll for long days without nesting another scroll
            // view inside an outer `ScrollView`. SwiftUI extends
            // its scroll content area into the safe-area inset
            // automatically, so the last row sits clear of the CTA
            // without any manual `safeAreaInset` here.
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
            // C55 polish v5 P1: zero out the inset-grouped section
            // top spacing. Default is ~8pt above the first section,
            // which made `daySection` jitter by 2-4pt when the body
            // swapped between `EmptyState` (no list spacing) and
            // `List` (with the spacing) — `addCoffeeCTA` then moved
            // by the same delta because it lives in
            // `.safeAreaInset(.bottom)` and follows parent height.
            // With `.listSectionSpacing(0)` both branches anchor at
            // the same y-offset.
            .listSectionSpacing(0)
            .scrollContentBackground(.hidden)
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

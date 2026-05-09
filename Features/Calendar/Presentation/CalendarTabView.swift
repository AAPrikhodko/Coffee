import SwiftUI

/// Top-level Calendar tab (C54).
///
/// **Scope of this checkpoint:** UICalendarView grid + dot
/// decorations + a minimal day-detail recap below the grid that
/// proves selection round-trips between SwiftUI and the UIKit
/// bridge. Full day-detail list (rows, swipe-to-delete) and the
/// sticky "Add coffee" bottom CTA arrive in **C55**.
///
/// Lifecycle ownership
/// -------------------
///
/// `CalendarTabViewModel` is created in `RootView.case .main` and
/// kept alive across tab switches (matches `ChartsView`'s pattern).
/// We accept it as `@Bindable`; `start()` is idempotent so re-entries
/// from tab switches are no-ops.
struct CalendarTabView: View {

    @Bindable var viewModel: CalendarTabViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    grid
                    daySummary
                }
                .padding(.vertical, AppSpacing.md)
            }
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("tab.calendar.title")
            .task { await viewModel.start() }
        }
    }

    // MARK: - Sections

    private var grid: some View {
        // `UICalendarView` reports its own intrinsic height once it
        // measures the visible month, but `UIViewRepresentable`
        // doesn't propagate that to SwiftUI's layout pass — without
        // a frame hint the grid collapses to ~0pt on first render.
        // 380pt fits a 6-row month (the longest layout) at default
        // dynamic-type without scrolling internally.
        CalendarMonthGridView(viewModel: viewModel)
            .frame(minHeight: 380)
            .padding(.horizontal, AppSpacing.md)
    }

    @ViewBuilder
    private var daySummary: some View {
        if let day = viewModel.selectedDay {
            // C54 placeholder: just a recap card to confirm the
            // selection bridge works end-to-end. C55 replaces this
            // with `LazyVStack` of `ChartsRecordRow` + swipe-actions
            // + the sticky "Add coffee" CTA.
            AppCard {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(Self.dayDetailTitle(date: day))
                        .font(AppTypography.headline)
                        .foregroundStyle(Color.app.textPrimary)
                    let count = viewModel.recordsForSelectedDay().count
                    if count == 0 {
                        Text("calendar.dayDetail.noRecords")
                            .font(AppTypography.subheadline)
                            .foregroundStyle(Color.app.textSecondary)
                    } else {
                        Text("charts.records.count \(count)")
                            .font(AppTypography.subheadline)
                            .foregroundStyle(Color.app.textSecondary)
                            .monospacedDigit()
                    }
                }
            }
            .padding(.horizontal, AppSpacing.md)
        }
    }

    // MARK: - Helpers

    /// Pre-formatted title for the day-detail recap, e.g.
    /// "May 8" / "8 мая". Cached as a static so the formatter
    /// isn't rebuilt on every body — the legacy `CalendarDayView`
    /// did this in `body` and showed up as a hot spot in the
    /// scroll-time profile (see kickoff "Уроки из legacy").
    private static let dayHeaderFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter
    }()

    private static func dayDetailTitle(date: Date) -> String {
        dayHeaderFormatter.string(from: date)
    }
}

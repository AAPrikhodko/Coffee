import SwiftUI

/// `.medium`-detent detail sheet for a single Home v2 insight (C70,
/// E2 in the plan).
///
/// Layout (vertical):
///
/// ```
/// ┌─ drag indicator ─────────────────────┐
/// │                                      │
/// │           [○ 56pt brand]             │
/// │                                      │
/// │           Title (.title2 rounded)    │
/// │           Description (body 2ndary)  │
/// │                                      │
/// │   • Stat row 1 (subheadline)         │
/// │   • Stat row 2 (subheadline, opt.)   │
/// │                                      │
/// │                  ┌────────────┐      │
/// │                  │   Close    │      │
/// │                  └────────────┘      │
/// └──────────────────────────────────────┘
/// ```
///
/// Why a single sheet for all 8 insights
/// ------------------------------------
///
/// Each insight kind would otherwise need its own sheet view (an
/// 8-case branch in `HomeView`). The content builder already produces
/// `DetailContent` with the same shape for every kind, so the sheet
/// reduces to "render the title + description + N stat rows" — no
/// per-kind UI logic, just data. Adding a 9th insight in a future
/// phase needs zero edits here.
///
/// Detent strategy
/// ---------------
///
/// Text-only insights (no chart) stay single-detent `.medium`:
/// **glance** is the role — read the headline, see a narrative fact,
/// dismiss. Apple Wallet's transaction-details idiom.
///
/// Chart-equipped insights (C72: favourite-drink donut, streak
/// heatmap, time-of-day histogram, lifetime sparkline) ship as
/// `[.medium, .large]` with `.large` as the default. The chart adds
/// ~140pt of vertical content that doesn't fit comfortably inside
/// `.medium` alongside icon + title + description + 2-3 bullets, and
/// `.large` matches the Apple Health "metric detail" pattern (full-
/// height sheet anchored by a chart, swipe-down to dismiss). Users
/// who prefer the partial view can drag down to `.medium` and the
/// chart simply scrolls.
public struct HomeInsightDetailSheet: View {

    @Environment(\.dismiss) private var dismiss

    public let content: HomeInsightContentBuilder.DetailContent

    public init(content: HomeInsightContentBuilder.DetailContent) {
        self.content = content
    }

    public var body: some View {
        // Scrolling wrapper so the .medium detent can still reach
        // every row when the chart-equipped sheet is dragged down
        // from .large. Without it the chart + bullets would just
        // get clipped at the .medium height.
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: AppSpacing.md) {
                    Image(systemName: content.symbolName)
                        .font(.system(size: 48, weight: .semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                        .symbolRenderingMode(.hierarchical)
                        .frame(width: 64, height: 64)
                        .background(
                            Circle().fill(Color.app.brandPrimary.opacity(0.10))
                        )
                        .accessibilityHidden(true)

                    Text(content.title)
                        .font(.app.title2.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                        .multilineTextAlignment(.center)

                    Text(content.description)
                        .font(.app.body)
                        .foregroundStyle(Color.app.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, AppSpacing.xl)
                .padding(.horizontal, AppSpacing.lg)

                if let chart = content.chart {
                    HomeInsightChartView(chart: chart)
                        .padding(.horizontal, AppSpacing.lg)
                        .padding(.top, AppSpacing.lg)
                }

                if !content.stats.isEmpty {
                    VStack(alignment: .leading, spacing: AppSpacing.sm) {
                        ForEach(Array(content.stats.enumerated()), id: \.offset) { _, stat in
                            statRow(stat)
                        }
                    }
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.lg)
                }

                AppButton.secondary(
                    "home.insights.detail.close",
                    size: .medium
                ) {
                    dismiss()
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.xl)
                .padding(.bottom, AppSpacing.lg)
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.app.background)
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.app.background)
    }

    /// Chart-equipped insights need the extra vertical room; text-
    /// only insights keep the original single-detent feel so they
    /// don't accidentally suggest "swipe up for more" when there
    /// isn't more.
    private var detents: Set<PresentationDetent> {
        content.chart == nil ? [.medium] : [.medium, .large]
    }

    /// One narrative stat line. Brand-tinted dot leads the eye, text
    /// is `.subheadline` so it reads as supporting detail rather than
    /// secondary content (the description above is already at body).
    @ViewBuilder
    private func statRow(_ stat: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            Circle()
                .fill(Color.app.brandPrimary)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)

            stat
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

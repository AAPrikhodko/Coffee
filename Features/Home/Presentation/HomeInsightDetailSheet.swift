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
/// Why `.medium` instead of `.large`
/// ---------------------------------
///
/// The detail sheet's role is **glance** — read the headline, see one
/// or two narrative facts, dismiss. A full-screen sheet would imply
/// "there's more here to explore" when there isn't (mini-charts are
/// deferred to C72 per plan M3.a). `.medium` matches Apple Wallet's
/// transaction details idiom — partial sheet, swipe-down to dismiss,
/// background context still visible.
public struct HomeInsightDetailSheet: View {

    @Environment(\.dismiss) private var dismiss

    public let content: HomeInsightContentBuilder.DetailContent

    public init(content: HomeInsightContentBuilder.DetailContent) {
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Centred hero column. We push the icon + title group
            // visually to the middle (HStack of Spacer / VStack /
            // Spacer would also work; centring the VStack with
            // .frame(maxWidth:) is simpler and respects Dynamic
            // Type wrapping naturally).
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

            if !content.stats.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    ForEach(Array(content.stats.enumerated()), id: \.offset) { _, stat in
                        statRow(stat)
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.lg)
            }

            Spacer(minLength: AppSpacing.lg)

            AppButton.secondary(
                "home.insights.detail.close",
                size: .medium
            ) {
                dismiss()
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.bottom, AppSpacing.lg)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.app.background)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.app.background)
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

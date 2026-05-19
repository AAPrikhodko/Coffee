import SwiftUI

/// Detail sheet for a single Home v2 insight (C70 baseline; R1 layout
/// + anchored Close introduced in C72 polish v1; multi-detent rule
/// rolled back to single `.medium` in C72 polish v1.1).
///
/// Layout (R1 — Apple Health "metric header"):
///
/// ```
/// ┌─ drag indicator ────────────────────────┐
/// │ ╔══════════╗   MOSCOW                   │ ← heroValue: large, bold-rounded
/// │ ║  icon    ║   Home base                │ ← title:     subheadline secondary
/// │ ╚══════════╝   Where you have most cups │ ← description: footnote secondary
/// │                                         │
/// │  [chart  140pt]?                        │ ← optional viz (4 of 9 insights)
/// │                                         │
/// │  • Stat row 1                           │ ← supporting bullets
/// │  • Stat row 2 ?                         │
/// │                                         │
/// │  ─── safeAreaInset(.bottom) ─────────── │
/// │              ┌────────────┐             │
/// │              │   Close    │             │ ← anchored, not in scroll
/// │              └────────────┘             │
/// └─────────────────────────────────────────┘
/// ```
///
/// Why R1 (and not the C72 centered-stack)
/// ----------------------------------------
///
/// The original C70/C72 centred layout had three weaknesses surfaced
/// by manual smoke after C72:
///
/// 1. **No "value" at a glance** — the user knows from the tile that
///    Cappuccino is their go-to; on the detail sheet they expect to
///    see that value front-and-centre. Centred title without a value
///    row buries it inside the bullets.
/// 2. **Wasted vertical space** — icon row + title row + description
///    row + empty space ate ~166pt before any data showed up. Adding
///    a 140pt chart blew past `.medium` (~415pt) and forced `.large`.
/// 3. **Centred "Close" floated** — wrapped in the scroll view, the
///    `Spacer(minLength:)` could not anchor it to the bottom of the
///    detent, so on chart-equipped sheets it dropped to the middle
///    of the visible area instead of staying at the foot.
///
/// R1 puts the value on top-right (Apple Health pattern), saves
/// ~80pt of vertical, and unsticks Close from the scroll geometry by
/// living in `safeAreaInset(.bottom)`. Chart-equipped sheets now fit
/// `.medium` with breathing room (text-only sheets fit trivially).
///
/// Detent strategy
/// ---------------
///
/// Single-detent `.medium` for every insight (C72 polish v1.1).
///
/// The earlier polish-v1 rule offered `[.medium, .large]` for chart-
/// equipped sheets with `.large` as the default, on the theory that
/// charts deserve "room to breathe". Manual smoke proved otherwise —
/// `.large` left ~50% of the sheet empty on every chart insight
/// because the R1 header is compact enough that even chart + bullets
/// only consume ~400pt. The empty space read as "unfinished content",
/// not "generous padding".
///
/// Reverting to single `.medium` everywhere: ScrollView inside the
/// sheet absorbs any rare overflow (Dynamic Type at xxLarge with the
/// longest insight description), Close stays anchored via
/// `safeAreaInset(.bottom)`, no more `@State + selection:` plumbing.
public struct HomeInsightDetailSheet: View {

    @Environment(\.dismiss) private var dismiss

    public let content: HomeInsightContentBuilder.DetailContent

    public init(content: HomeInsightContentBuilder.DetailContent) {
        self.content = content
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                heroHeader

                if let chart = content.chart {
                    HomeInsightChartView(chart: chart)
                }

                if !content.stats.isEmpty {
                    VStack(alignment: .leading, spacing: AppSpacing.sm) {
                        ForEach(Array(content.stats.enumerated()), id: \.offset) { _, stat in
                            statRow(stat)
                        }
                    }
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.xl)
            .padding(.bottom, AppSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.app.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            closeButton
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.app.background)
    }

    // MARK: - Layout

    /// R1 2-column header: brand-tinted icon disc on the left, value-
    /// led text stack on the right.
    private var heroHeader: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: content.symbolName)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.app.brandPrimary.opacity(0.10)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                heroValueText

                Text(content.title)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(content.description)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Value renderer. Numeric values get bold weight + monospaced
    /// digit (no jitter on tick-up); text values stay semibold so
    /// long names ("Cappuccino", "New York City") read as text, not
    /// numbers. `.title2` sits between the body and the system title
    /// — large enough to anchor the sheet, small enough that "São
    /// Francisco" fits without truncation at xxxLarge.
    @ViewBuilder
    private var heroValueText: some View {
        if content.heroValueIsNumeric {
            content.heroValue
                .font(.app.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        } else {
            content.heroValue
                .font(.app.title2.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
    }

    /// Anchored-bottom Close button. Lives in `safeAreaInset(.bottom)`
    /// rather than at the bottom of the scroll content so it stays
    /// glued to the foot of the detent — chart-equipped sheets that
    /// outgrow `.medium` no longer have Close float into the middle
    /// of the visible area. The button's own padding controls visual
    /// breathing room; the inset itself contributes zero spacing
    /// (`spacing: 0` on `safeAreaInset`).
    private var closeButton: some View {
        AppButton.secondary(
            "home.insights.detail.close",
            size: .medium
        ) {
            dismiss()
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .background(Color.app.background)
    }

    /// One narrative stat line. Brand-tinted dot leads the eye, text
    /// is `.subheadline` so it reads as supporting detail rather than
    /// secondary content (the hero value above is already the
    /// headline).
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

import SwiftUI

/// Full-width insight tile — the single tile shape used everywhere
/// in Home v2's insight zone after **C93** (Phase 8.5 #7).
///
/// Pre-C93 the zone had three different shapes with three different
/// chromes:
///
/// 1. `HomeInsightHero` — full-width, brand-tinted, single hero card
///    at the top.
/// 2. `HomeInsightTile` (compact / wide) — 96pt 2-column grid cells,
///    occasionally span-2 wide for orphans.
/// 3. `HomeLatestSipFooter` — full-width record-shaped footer.
///
/// Three chromes for one semantic unit ("a fact about your coffee
/// life") forced the eye to relearn the layout for each tile.
/// **C93** collapses (1) and (2) into this single full-width strip
/// modelled on (3) — same visual rhythm as `HomeLatestSipFooter`,
/// just with insight-shaped content. `HomeInsightHero` and
/// `HomeInsightGrid` are deleted; `HomeLatestSipFooter` stays
/// (record-shaped icon — drink emoji / asset / SF Symbol — is a
/// distinct semantics, not chrome) and visually reads as a sibling.
///
/// Layout
/// ------
///
/// ```
/// ┌────────────────────────────────────────────────────────────┐
/// │ [44pt chip] EYEBROW                       [trailing]    >  │
/// │             Primary value (body.semibold)                  │
/// │             Secondary line (footnote)                      │
/// └────────────────────────────────────────────────────────────┘
/// ```
///
/// - Icon-chip: 44pt circle, `brandPrimary.opacity(0.10)` fill, SF
///   Symbol inside (semibold 22pt). Matches `HomeLatestSipFooter`'s
///   drink avatar disc 1:1 in size and chrome — different content,
///   identical anchor.
/// - Eyebrow: footnote.semibold uppercase textSecondary, single
///   line, leading-aligned at the top.
/// - Primary: body.semibold textPrimary, single line. Numeric
///   primaries (cup counts, prices) gain `.monospacedDigit()`.
/// - Secondary (optional): footnote textSecondary, single line.
///   Tiles without a secondary collapse to a tighter layout — the
///   eyebrow + primary stack still fits the same 76pt visual height
///   so vertical rhythm holds across the deck.
/// - Trailing (optional): body.semibold (or `.monospacedDigit()`
///   when numeric) textPrimary, sits to the right of the text
///   stack. Used for the secondary number that "belongs to" the
///   primary headline (lifetime → `{spent}`; biggestSpend → price;
///   bestRatedDrink → `★ X.X`).
/// - Chevron: 13pt textTertiary, far right. Indicates the whole
///   card opens a detail sheet.
///
/// Tap behaviour is unchanged from C70 — whole card is one button,
/// routes to `HomeInsightDetailSheet` via the `onTap` closure.
public struct HomeInsightTile: View {

    /// Total outer height baseline (without secondary line). With
    /// secondary the tile grows to ~76pt; without — collapses to
    /// ~64pt. Both fit cleanly inside the same scroll rhythm —
    /// `padding(AppSpacing.md)` on top/bottom + intrinsic content
    /// height stays predictable.
    static let baselineHeight: CGFloat = 64

    public let content: HomeInsightContentBuilder.TileContent
    public let onTap: () -> Void

    public init(
        content: HomeInsightContentBuilder.TileContent,
        onTap: @escaping () -> Void
    ) {
        self.content = content
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: AppSpacing.md) {
                iconChip
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(content.title)
                        .font(.app.footnote.weight(.semibold))
                        .foregroundStyle(Color.app.textSecondary)
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    primaryText

                    if let secondary = content.secondary {
                        secondary
                            .font(.app.footnote)
                            .foregroundStyle(Color.app.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }

                Spacer(minLength: AppSpacing.sm)

                if let trailing = content.trailing {
                    trailingText(trailing)
                }

                Image(systemName: "chevron.right")
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(AppSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .compositingGroup()
            .appShadow(.soft)
            .contentShape(AppShape.lg)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Subviews

    /// 44pt brand-tinted disc with the kind's SF Symbol. Mirrors
    /// `HomeLatestSipFooter.drinkAvatar`'s chrome (circle + tint +
    /// 22pt glyph) so the two surfaces visually match without
    /// having to share a parent struct.
    private var iconChip: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.10))
            Image(systemName: content.symbolName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var primaryText: some View {
        if content.primaryIsNumeric {
            content.primary
                .font(.app.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            content.primary
                .font(.app.body.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder
    private func trailingText(_ trailing: HomeInsightContentBuilder.TileContent.Trailing) -> some View {
        if trailing.isNumeric {
            trailing.text
                .font(.app.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            trailing.text
                .font(.app.body.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

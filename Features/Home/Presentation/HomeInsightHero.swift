import SwiftUI

/// Full-width hero insight card (N7 — top of the Home v2 insight zone,
/// C70).
///
/// Layout:
///
/// ```
/// ┌─────────────────────────────────────────────────────────┐
/// │ [○ 40pt]                                                │
/// │                                                         │
/// │ EYEBROW                                                 │
/// │ Headline narrative (1-2 lines) — the story of the day   │
/// │ Sub-stat in footnote (1 line)                           │
/// └─────────────────────────────────────────────────────────┘
/// ```
///
/// - Icon: 40pt SF Symbol, brand-tinted, hierarchical rendering.
/// - Eyebrow: footnote uppercase textSecondary, single line.
/// - Headline: `.title3` semibold, up to 2 lines (no truncation under
///   default Dynamic Type; shrinks to 0.75x on xxxLarge before lineLimit
///   takes over).
/// - Sub-stat: footnote textSecondary, single line. Optional.
///
/// Background: `brandPrimary.opacity(0.06)` + AppShape.xl + 0.5pt
/// brand stroke. Distinct from the regular `AppCard` surfaceRaised
/// so the hero reads as "the special one" without resorting to a
/// loud accent fill.
///
/// Tap target: the whole card. Routed to the same `HomeInsightDetailSheet`
/// as the grid tiles (per plan G8 — hero tap and grid tap surface the
/// same sheet, so the user only has to learn one interaction).
public struct HomeInsightHero: View {

    public let content: HomeInsightContentBuilder.HeroContent
    public let onTap: () -> Void

    public init(
        content: HomeInsightContentBuilder.HeroContent,
        onTap: @escaping () -> Void
    ) {
        self.content = content
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: AppSpacing.lg) {
                Image(systemName: content.symbolName)
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44, alignment: .top)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(content.title)
                        .font(.app.footnote.weight(.semibold))
                        .foregroundStyle(Color.app.textSecondary)
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    content.headline
                        .font(.app.title3.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if let subStat = content.subStat {
                        subStat
                            .font(.app.footnote)
                            .foregroundStyle(Color.app.textSecondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(AppSpacing.lg)
            .background(AppShape.xl.fill(Color.app.brandPrimary.opacity(0.06)))
            .overlay(AppShape.xl.stroke(Color.app.brandPrimary.opacity(0.18), lineWidth: 0.5))
            .contentShape(AppShape.xl)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

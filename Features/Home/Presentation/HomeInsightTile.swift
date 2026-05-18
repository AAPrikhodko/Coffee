import SwiftUI

/// Compact insight tile (N6 — used inside `HomeInsightGrid`, C70).
///
/// Layout:
///
/// ```
/// ┌───────────────────────────────────────┐
/// │  [○]  Eyebrow title (small)           │
/// │       Primary value (big)             │
/// │       Secondary unit / caption        │
/// └───────────────────────────────────────┘
/// ```
///
/// - Icon: 24pt SF Symbol, brand-tinted, top-left.
/// - Title: footnote uppercase textSecondary — eyebrow / category label
///   (e.g. "Your go-to"). One line, no truncation expected at default
///   Dynamic Type.
/// - Primary: `.title3` semibold (bold + monospaced-digit when the
///   value is numeric, regular semibold for names). Two-line cap so a
///   long city name ("New York City") fits without horizontal
///   truncation.
/// - Secondary: footnote textSecondary, single line, optional.
///
/// Background: `surfaceRaised` + AppShape.lg + soft shadow + 0.5pt
/// borderSubtle. Tap target = whole tile, wrapped in a plain Button so
/// VoiceOver picks it up as a single element.
///
/// Why no fixed height
/// -------------------
///
/// The tile's intrinsic height (~96-110pt depending on whether
/// `secondary` is present and how Dynamic Type stretches the text)
/// is used by `LazyVGrid` to align rows. Pinning a fixed height
/// (e.g. 80pt) would clip Russian translations of "in a row" or
/// "Your go-to" at xxxLarge. The grid's `spacing` parameter keeps
/// rows visually even even when individual tiles differ by a few
/// points.
public struct HomeInsightTile: View {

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
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Image(systemName: content.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AppSpacing.md)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .appShadow(.soft)
            .contentShape(AppShape.lg)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// Primary value renderer. Splits on `primaryIsNumeric` so number
    /// / price values get monospaced-digit treatment (no jitter when
    /// the count ticks up) and bold weight (data first), while name
    /// values stay regular semibold (text-like).
    @ViewBuilder
    private var primaryText: some View {
        if content.primaryIsNumeric {
            content.primary
                .font(.app.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.65)
        } else {
            content.primary
                .font(.app.title3.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.65)
        }
    }
}

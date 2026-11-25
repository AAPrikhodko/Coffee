import SwiftUI

/// One cell of the Home "You & your coffee" grid (**C113**).
///
/// Styled after an earned `AchievementGridTile` so stats and badges
/// read as one family: warm `brandPrimary → brandSecondary` gradient,
/// 40×40 glass icon-chip, `textOnBrand` copy. C93 had collapsed the
/// deck into full-width rows; manual smoke asked for the contrast and
/// shape of the achievement tiles instead.
///
/// ```
/// ┌──────────────────────┐
/// │ [chip]             › │
/// │                      │   fixed gap, same on every tile
/// │ EYEBROW              │
/// │ Primary (title3)     │   one line
/// │ Secondary (caption)  │   one line
/// └──────────────────────┘
/// ```
///
/// Every kind fills the same three lines, so tiles share one height;
/// the parent `Grid` still stretches a row to its taller tile when
/// Dynamic Type differs between them.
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
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                iconRow
                VStack(alignment: .leading, spacing: 2) {
                    Text(content.title)
                        .font(.app.caption1.weight(.semibold))
                        .foregroundStyle(Color.app.textOnBrand.opacity(0.78))
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    styledNumeric(content.primary, isNumeric: content.primaryIsNumeric)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundStyle(Color.app.textOnBrand)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    // A broken streak has no fact to add; the empty line
                    // keeps its tile the same height as its neighbours.
                    (content.secondary ?? Text(verbatim: " "))
                        .font(.app.caption1)
                        .monospacedDigit()
                        .foregroundStyle(Color.app.textOnBrand.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(AppSpacing.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                LinearGradient(
                    colors: [Color.app.brandPrimary, Color.app.brandSecondary],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Subviews

    private var iconRow: some View {
        HStack(alignment: .top, spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 40, height: 40)
                Image(systemName: content.symbolName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.app.textOnBrand)
                    .symbolRenderingMode(.monochrome)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textOnBrand.opacity(0.6))
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func styledNumeric(_ text: Text, isNumeric: Bool) -> some View {
        if isNumeric {
            text.monospacedDigit()
        } else {
            text
        }
    }
}

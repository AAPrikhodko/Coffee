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
/// │                      │
/// │ EYEBROW              │
/// │ Primary (title3)     │   up to 2 lines
/// │ Trailing value       │   lifetime spent, price, rating
/// │ Secondary (caption)  │   up to 2 lines
/// └──────────────────────┘
/// ```
///
/// Height is a floor, not a size: the parent `Grid` stretches both
/// tiles of a row to the taller one, so large Dynamic Type grows the
/// row instead of truncating.
public struct HomeInsightTile: View {

    static let minHeight: CGFloat = 148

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
                iconRow
                Spacer(minLength: 0)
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
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)

                    if let trailing = content.trailing {
                        styledNumeric(trailing.text, isNumeric: trailing.isNumeric)
                            .font(.app.subheadline.weight(.semibold))
                            .foregroundStyle(Color.app.textOnBrand)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }

                    if let secondary = content.secondary {
                        secondary
                            .font(.app.caption1)
                            .foregroundStyle(Color.app.textOnBrand.opacity(0.78))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(AppSpacing.md)
            .frame(
                maxWidth: .infinity,
                minHeight: Self.minHeight,
                maxHeight: .infinity,
                alignment: .topLeading
            )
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

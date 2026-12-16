import SwiftUI

/// One cell of the Home "Coffee insights" grid (**C113**).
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
    /// Home's portrait card (2026-12-15): two lines — eyebrow and value —
    /// with no icon chip; the secondary fact lives in the detail sheet.
    public let isCompact: Bool

    public init(
        content: HomeInsightContentBuilder.TileContent,
        isCompact: Bool = false,
        onTap: @escaping () -> Void
    ) {
        self.content = content
        self.isCompact = isCompact
        self.onTap = onTap
    }

    private var cornerRadius: CGFloat { isCompact ? 14 : 20 }

    public var body: some View {
        if isCompact { compactBody } else { fullBody }
    }

    /// Variant C (2026-12-15): three to a row in the portrait card, a
    /// soft brand tint so the filled "Add coffee" stays the only loud
    /// thing on the screen.
    ///
    /// 2026-12-16: every tile is at least three lines tall — eyebrow
    /// plus two value lines — and every tile uses the same two fonts
    /// with no shrinking. The eyebrow sits on top, the value at the
    /// bottom, the middle stays empty. A long eyebrow ("Последний
    /// кофе") wraps instead of shrinking; the Grid then raises the
    /// whole row, so a row stays even.
    private var compactBody: some View {
        Button(action: onTap) {
            ZStack(alignment: .topLeading) {
                // The least height: an eyebrow line and two value lines.
                VStack(alignment: .leading, spacing: 2) {
                    compactEyebrow(Text(verbatim: "A"))
                    compactValue(Text(verbatim: "A\nA"))
                }
                .hidden()

                VStack(alignment: .leading, spacing: 2) {
                    compactEyebrow(Text(content.title))
                    Spacer(minLength: 0)
                    compactValue(styledNumeric(content.primary, isNumeric: content.primaryIsNumeric))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, AppSpacing.sm - 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.app.brandPrimary.opacity(0.09))
            )
            .contentShape(.rect(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var fullBody: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                if !isCompact { iconRow }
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

                    if !isCompact {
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
            }
            .multilineTextAlignment(.leading)
            .padding(isCompact ? AppSpacing.sm + 4 : AppSpacing.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                LinearGradient(
                    colors: [Color.app.brandPrimary, Color.app.brandSecondary],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Subviews

    private func compactEyebrow(_ text: some View) -> some View {
        text
            .font(.app.caption2.weight(.semibold))
            .foregroundStyle(Color.app.brandSecondary)
            .textCase(.uppercase)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func compactValue(_ text: some View) -> some View {
        text
            .font(.system(.footnote, design: .rounded).weight(.bold))
            .foregroundStyle(Color.app.textPrimary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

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

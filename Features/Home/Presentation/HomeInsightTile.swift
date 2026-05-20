import SwiftUI

/// Compact or wide insight tile (N6 — used inside `HomeInsightGrid`, C70;
/// C72 polish v2 adds `.wide` for the orphan full-row tile).
///
/// **Compact** (2-column grid cell):
///
/// ```
/// [icon]                    YOUR GO-TO   ← title, trailing, semibold eyebrow
/// Latte                     ← primary, leading
/// 7 cups                    ← secondary, leading
/// ```
///
/// **Wide** (orphan span-2 row — e.g. lifetime when the grid has an odd count):
///
/// ```
/// [icon 44pt]  YOUR JOURNEY
///              142 cups
///              since 2024
/// ```
///
/// Horizontal like `HomeLatestSipFooter` so the extra width carries content
/// instead of leaving empty space on the right.
public struct HomeInsightTile: View {

    /// Total outer height of a compact tile (padding included).
    /// Tweak here if tiles feel too tall or clip — grid rows use the
    /// same value in `HomeInsightGrid.rowView`.
    static let compactHeight: CGFloat = 96

    public enum Layout: Sendable {
        case compact
        case wide
    }

    public let content: HomeInsightContentBuilder.TileContent
    public let layout: Layout
    public let onTap: () -> Void

    public init(
        content: HomeInsightContentBuilder.TileContent,
        layout: Layout = .compact,
        onTap: @escaping () -> Void
    ) {
        self.content = content
        self.layout = layout
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            Group {
                switch layout {
                case .compact:
                    compactBody
                case .wide:
                    wideBody
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AppSpacing.md)
            .frame(height: layout == .compact ? Self.compactHeight : nil, alignment: .top)
            .clipped()
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .compositingGroup()
            .appShadow(.soft)
            .contentShape(AppShape.lg)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Compact (C72 polish v2)

    private var compactBody: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(alignment: .top, spacing: AppSpacing.sm) {
                tileIcon

                Spacer(minLength: AppSpacing.xs)

                Text(content.title)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .textCase(.uppercase)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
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
    }

    // MARK: - Wide (orphan full-row)

    private var wideBody: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            tileIcon
                .frame(width: 44, height: 44)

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

            Spacer(minLength: AppSpacing.sm)
        }
    }

    private var tileIcon: some View {
        Image(systemName: content.symbolName)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(Color.app.brandPrimary)
            .symbolRenderingMode(.hierarchical)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var primaryText: some View {
        if content.primaryIsNumeric {
            content.primary
                .font(.app.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(layout == .compact ? 1 : 2)
                .minimumScaleFactor(0.65)
        } else {
            content.primary
                .font(.app.title3.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(layout == .compact ? 1 : 2)
                .minimumScaleFactor(0.65)
        }
    }
}

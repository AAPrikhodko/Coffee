import SwiftUI

/// Home header's achievements line (decided 2026-12-15): replaces the
/// horizontal strip, which read too much like the insight tiles.
///
/// ```
/// 🏅🥇✈️  Achievements 5 of 8   ━━━░░  •  ›
/// ```
///
/// Overlapping 28 pt badges in the strip's unlocked style, a count, a
/// thin progress bar, a dot while something earned has not been seen,
/// and a chevron. The whole row is one button to the collection.
struct AchievementSummaryRow: View {

    let summary: AchievementSummary
    let hasNew: Bool
    let onTap: () -> Void

    private let badgeSize: CGFloat = 28

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AppSpacing.md) {
                badges

                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("home.achievements.summary \(summary.earnedCount) \(summary.total)")
                        .font(.app.subheadline.weight(.medium))
                        .foregroundStyle(Color.app.textPrimary)
                        .monospacedDigit()
                        .lineLimit(1)
                    progressBar
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if hasNew {
                    Circle()
                        .fill(Color.app.error)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }

                Image(app: .chevronRight)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("home.achievements.summary \(summary.earnedCount) \(summary.total)"))
        .accessibilityValue(hasNew ? Text("home.achievements.new") : Text(verbatim: ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.achievements.summary")
    }

    private var badges: some View {
        HStack(spacing: -AppSpacing.sm) {
            ForEach(Array(summary.badgeIDs.enumerated()), id: \.element) { index, id in
                badge(id)
                    .zIndex(Double(summary.badgeIDs.count - index))
            }
        }
        .accessibilityHidden(true)
    }

    private func badge(_ id: AchievementID) -> some View {
        ZStack {
            Circle()
                .fill(summary.badgesAreEarned
                      ? Color.app.brandPrimary
                      : Color.app.brandPrimary.opacity(0.12))
            if let symbol = AchievementCatalog.entry(for: id)?.symbolName {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(summary.badgesAreEarned ? Color.white : Color.app.textTertiary)
                    .symbolRenderingMode(.monochrome)
            }
        }
        .frame(width: badgeSize, height: badgeSize)
        .overlay(Circle().stroke(Color.app.background, lineWidth: 2))
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.app.brandPrimary.opacity(0.15))
                Capsule()
                    .fill(Color.app.brandPrimary)
                    .frame(width: proxy.size.width * summary.fraction)
            }
        }
        .frame(height: 4)
        .frame(maxWidth: 160)
        .accessibilityHidden(true)
    }
}

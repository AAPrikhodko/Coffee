import SwiftUI

/// Half-sheet detail card for one unlocked achievement (C69 — Home v2
/// identity strip tap-target).
///
/// Layout (top → bottom):
///
/// 1. **Hero symbol** — 64pt SF Symbol in tier-tinted circle, scales
///    with Dynamic Type but capped to avoid swallowing the sheet.
/// 2. **Tier chip** — small Capsule with localised "Common / Rare /
///    Epic" label. Position above title (not adjacent) so the user
///    reads "Rare achievement: Streak keeper" rather than "Streak
///    keeper • Rare" which feels like metadata noise.
/// 3. **Title** — large rounded-semibold, localised from
///    `AchievementCatalog.titleKey`.
/// 4. **Description** — paragraph copy from `AchievementCatalog.descriptionKey`.
/// 5. **Unlocked on {date}** — footnote-sized footer line. Date
///    formatted via `.date.long` so it reads "May 17, 2026" / "17
///    мая 2026 г." in the user's locale.
///
/// Presentation
/// ------------
///
/// `.medium` detent only — the content is short enough not to need
/// `.large`, and locking to `.medium` keeps the dismiss-by-drag-down
/// gesture predictable. No CTA at the bottom: tapping outside or the
/// drag indicator dismisses. Phase 8 Achievements tab may add a
/// "Share" button here once unlock-event recording lands.
struct AchievementDetailSheet: View {

    let achievement: Achievement
    let entry: AchievementCatalogEntry

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: AppSpacing.lg) {
            hero
                .padding(.top, AppSpacing.xl)

            tierChip

            Text(LocalizedStringKey(entry.titleKey))
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.lg)

            Text(LocalizedStringKey(entry.descriptionKey))
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.xl)

            Spacer(minLength: AppSpacing.md)

            unlockedFooter
                .padding(.bottom, AppSpacing.xl)
        }
        .frame(maxWidth: .infinity)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.app.backgroundSecondary)
    }

    // MARK: - Subviews

    private var hero: some View {
        ZStack {
            Circle()
                .fill(tierTint)
                .frame(width: 96, height: 96)
            Image(systemName: entry.symbolName)
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Color.white)
                .symbolRenderingMode(.monochrome)
        }
        .accessibilityHidden(true)
    }

    private var tierChip: some View {
        Text(LocalizedStringKey(tierKey))
            .font(.app.caption1.weight(.semibold))
            .foregroundStyle(tierTint)
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, AppSpacing.xxs)
            .background(tierTint.opacity(0.12), in: Capsule())
            .textCase(.uppercase)
    }

    private var unlockedFooter: some View {
        Text(
            "achievement.detail.unlockedOn \(achievement.unlockedAt.formatted(date: .long, time: .omitted))"
        )
        .font(.app.footnote)
        .foregroundStyle(Color.app.textTertiary)
    }

    // MARK: - Tier helpers

    private var tierKey: String {
        switch achievement.tier {
        case .common: return "achievement.tier.common"
        case .rare:   return "achievement.tier.rare"
        case .epic:   return "achievement.tier.epic"
        }
    }

    private var tierTint: Color {
        switch achievement.tier {
        case .common: return Color.app.brandPrimary.opacity(0.55)
        case .rare:   return Color.app.brandPrimary.opacity(0.80)
        case .epic:   return Color.app.brandPrimary
        }
    }
}

#if DEBUG
#Preview("Detail — common (Newcomer)") {
    let achievement = Achievement(id: .newcomer, tier: .common, unlockedAt: .now)
    if let entry = AchievementCatalog.entry(for: .newcomer) {
        return Color.app.background
            .ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                AchievementDetailSheet(achievement: achievement, entry: entry)
            }
    } else {
        return Text("preview catalog missing")
    }
}

#Preview("Detail — epic (Traveller)") {
    let achievement = Achievement(id: .traveller, tier: .epic, unlockedAt: .now.addingTimeInterval(-86_400 * 12))
    if let entry = AchievementCatalog.entry(for: .traveller) {
        return Color.app.background
            .ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                AchievementDetailSheet(achievement: achievement, entry: entry)
            }
    } else {
        return Text("preview catalog missing")
    }
}
#endif

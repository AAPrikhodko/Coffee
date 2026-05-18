import SwiftUI

/// Half-sheet detail card for one unlocked achievement (C69 — Home v2
/// identity strip tap-target; C69 polish v1 added the narrative stat
/// row between description and footer).
///
/// Layout (top → bottom):
///
/// 1. **Hero symbol** — 96pt SF Symbol circle in tier-tinted brand.
/// 2. **Tier chip** — small Capsule with localised "Bronze / Silver /
///    Gold" label. Position above title (not adjacent) so the user
///    reads "Silver achievement: Streak keeper" rather than "Streak
///    keeper • Silver" which feels like metadata noise.
/// 3. **Title** — large rounded-semibold, localised from
///    `AchievementCatalog.titleKey`.
/// 4. **Description** — paragraph copy from `AchievementCatalog.descriptionKey`.
///    Phase 69-polish-v1 rewrote these in "Awarded for …" style so the
///    detail card directly answers "why did I get this?".
/// 5. **Narrative stat row** — per-achievement number that turns the
///    badge from "you got something" into "you've done N specifically".
///    Source: `AchievementDetailStats.stat(...)`. Hidden when the
///    helper returns nil (e.g. no convertible records for Big Spender).
/// 6. **Unlocked on {date}** — footnote-sized footer line. Date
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

    /// Pre-computed by the caller (`HomeView`) so the sheet stays
    /// free of `[Record]` / `FXSnapshot` deps. `nil` is rendered
    /// as "no stat row" rather than an empty/placeholder line.
    let stat: AchievementDetailStat?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: AppSpacing.md) {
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

            if let stat {
                statRow(stat)
                    .padding(.top, AppSpacing.sm)
            }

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

    /// Narrative stat row — small chart-tick icon + localised line.
    /// Apple Fitness "Activity awards" pattern: one number is enough
    /// to make the badge feel earned rather than ceremonial.
    @ViewBuilder
    private func statRow(_ stat: AchievementDetailStat) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
            statText(stat)
                .font(.app.subheadline.weight(.medium))
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(Color.app.brandPrimary.opacity(0.08), in: Capsule())
        .padding(.horizontal, AppSpacing.lg)
    }

    /// Per-stat `Text` builder — kept as `switch` (not a string-key
    /// table on the value type) so xcstrings auto-extraction sees
    /// each literal and emits the correct multi-arg key shape.
    @ViewBuilder
    private func statText(_ stat: AchievementDetailStat) -> some View {
        switch stat {
        case .daysSinceJoined(let days):
            Text("achievement.detail.stat.newcomer \(days)")
        case .distinctDrinkTypes(let count):
            Text("achievement.detail.stat.experimenter \(count)")
        case .morningPercent(let percent):
            Text("achievement.detail.stat.morningPerson \(percent)")
        case .drinkLoverShare(let count, let percent):
            Text("achievement.detail.stat.drinkLover \(count) \(percent)")
        case .longestStreak(let days):
            Text("achievement.detail.stat.streakKeeper \(days)")
        case .lifetimeSpend(let money):
            Text("achievement.detail.stat.bigSpender \(money.formatted())")
        case .distinctPlaces(let count):
            Text("achievement.detail.stat.explorer \(count)")
        case .distinctCountries(let count):
            Text("achievement.detail.stat.traveller \(count)")
        }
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

    /// Tier-driven tint — mirrors the AchievementStripView shading so
    /// the detail card reads as the same badge the user tapped. Phase
    /// 8 polish may swap these for distinct bronze/silver/gold hues
    /// (Apple Activity awards), but for v1 the brand-shaded approach
    /// keeps the coffee palette cohesive.
    private var tierTint: Color {
        switch achievement.tier {
        case .common: return Color.app.brandPrimary.opacity(0.55)
        case .rare:   return Color.app.brandPrimary.opacity(0.80)
        case .epic:   return Color.app.brandPrimary
        }
    }
}

#if DEBUG
#Preview("Detail — Bronze (Newcomer)") {
    let achievement = Achievement(id: .newcomer, tier: .common, unlockedAt: .now)
    if let entry = AchievementCatalog.entry(for: .newcomer) {
        return Color.app.background
            .ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                AchievementDetailSheet(
                    achievement: achievement,
                    entry: entry,
                    stat: .daysSinceJoined(3)
                )
            }
    } else {
        return Text("preview catalog missing")
    }
}

#Preview("Detail — Gold (Traveller)") {
    let achievement = Achievement(id: .traveller, tier: .epic, unlockedAt: .now.addingTimeInterval(-86_400 * 12))
    if let entry = AchievementCatalog.entry(for: .traveller) {
        return Color.app.background
            .ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                AchievementDetailSheet(
                    achievement: achievement,
                    entry: entry,
                    stat: .distinctCountries(4)
                )
            }
    } else {
        return Text("preview catalog missing")
    }
}
#endif

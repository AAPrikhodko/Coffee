import SwiftUI

/// Half-sheet detail card for one unlocked achievement (C69 introduced;
/// C81 simplified — dropped tier chip + "Unlocked on" footer per Phase 8
/// v1 spec, leaving a cleaner hero → title → description → narrative
/// stat layout. Locked-state handling (progress bar + engaging next-step
/// hint copy) lands in C82.
///
/// Layout (top → bottom):
///
/// 1. **Hero symbol** — 96pt SF Symbol on a brand-primary filled circle.
/// 2. **Title** — large rounded-semibold, localised from
///    `AchievementCatalog.titleKey`.
/// 3. **Description** — paragraph copy from `AchievementCatalog.descriptionKey`.
/// 4. **Narrative stat row** — per-achievement number that turns the
///    badge from "you got something" into "you've done N specifically".
///    Source: `AchievementDetailStats.stat(...)`. Hidden when the
///    helper returns nil (e.g. no convertible records for Big Spender).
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

            Spacer(minLength: AppSpacing.lg)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, AppSpacing.xl)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.app.backgroundSecondary)
    }

    // MARK: - Subviews

    private var hero: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary)
                .frame(width: 96, height: 96)
            Image(systemName: entry.symbolName)
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Color.white)
                .symbolRenderingMode(.monochrome)
        }
        .accessibilityHidden(true)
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

}

#if DEBUG
#Preview("Detail — Newcomer") {
    let achievement = Achievement(id: .newcomer)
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

#Preview("Detail — Traveller") {
    let achievement = Achievement(id: .traveller)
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

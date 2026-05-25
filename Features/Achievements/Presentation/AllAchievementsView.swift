import SwiftUI

/// Full-screen "All Achievements" surface (C83 placeholder; C84
/// replaces with the polished 2-column grid layout per Phase 8 v1
/// spec — brand-tinted gradient tiles for unlocked, desaturated
/// for locked, inline title + description + progress bar, tap →
/// `AchievementDetailSheet`).
///
/// Today this view exists solely so the strip's "View all" chip
/// has a working `.navigationDestination` target end-to-end. The
/// nav wiring (HomeView → AccountHeader → strip → onViewAllTap →
/// HomeView's destination push) is exercised by the placeholder
/// body; C84 swaps the body without changing any of the routing.
struct AllAchievementsView: View {

    let progresses: [AchievementProgress]

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.md) {
                // C83 polish v1: same unlocked-first ordering as the
                // Home strip, so the screen feels continuous when the
                // user taps "View all". C84 will revisit if grouping
                // headers ("Unlocked 3/8" / "Locked") get added.
                ForEach(progresses.sortedUnlockedFirst) { progress in
                    placeholderRow(progress)
                }
            }
            .padding(AppSpacing.lg)
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("home.achievementStrip.viewAll.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Minimal "id + state + count" row — pure placeholder. C84
    /// replaces this with a 2-column LazyVGrid of brand-tinted
    /// tiles (icon + title + description + progress bar inline).
    @ViewBuilder
    private func placeholderRow(_ progress: AchievementProgress) -> some View {
        HStack(spacing: AppSpacing.md) {
            if let entry = AchievementCatalog.entry(for: progress.id) {
                Image(systemName: entry.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(
                        progress.isUnlocked
                            ? Color.app.brandPrimary
                            : Color.app.textTertiary
                    )
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(LocalizedStringKey(entry.titleKey))
                        .font(.app.headline)
                        .foregroundStyle(Color.app.textPrimary)
                    if !progress.isUnlocked {
                        Text("achievement.progress.count \(progress.current) \(progress.target)")
                            .font(.app.footnote)
                            .foregroundStyle(Color.app.textSecondary)
                            .monospacedDigit()
                    }
                }
            }
            Spacer()
        }
        .padding(AppSpacing.md)
        .background(Color.app.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

#if DEBUG
#Preview("All achievements — mixed (placeholder)") {
    NavigationStack {
        AllAchievementsView(
            progresses: [
                .init(id: .newcomer, current: 1, target: 1),
                .init(id: .experimenter, current: 3, target: 5),
                .init(id: .morningPerson, current: 8, target: 20),
                .init(id: .drinkLover, current: 12, target: 20),
                .init(id: .streakKeeper, current: 1, target: 10),
                .init(id: .bigSpender, current: 30, target: 60),
                .init(id: .explorer, current: 4, target: 10),
                .init(id: .traveller, current: 1, target: 3)
            ]
        )
    }
}
#endif

import SwiftUI

/// Full-screen "All Achievements" surface (C84 — replaces the C83
/// placeholder). Renders all 8 catalog achievements as a 2-column
/// `LazyVGrid` of `AchievementGridTile`s; tap on any tile bubbles
/// up via `onTap` so the parent (`HomeView`) can present its
/// existing `AchievementDetailSheet`.
///
/// Why the sheet lives on the parent
/// ----------------------------------
///
/// The detail sheet needs `records` + `profile` + `fxSnapshot` to
/// build the unlocked-branch narrative stat (Big Spender's lifetime
/// total, Drink Lover's percentage share, …). All three live on
/// `HomeViewModel`, and the C83 routing already wires them in
/// `HomeView`. Re-threading them through `AccountHeader` and the
/// strip just to also reach this screen would duplicate the
/// dependency chain. The `onTap: (AchievementID) -> Void` callback
/// keeps this view a pure renderer of `[AchievementProgress]`,
/// matching the strip's shape — one less boundary to maintain.
///
/// Ordering matches the strip (`sortedUnlockedFirst`) so navigating
/// between the two screens never reshuffles the user's mental list.
struct AllAchievementsView: View {

    let progresses: [AchievementProgress]
    /// Set of `AchievementID.rawValue`s the user was ever celebrated
    /// for on this device — sourced from `HomeViewModel.celebratedIDs`.
    /// Forwarded into each `AchievementGridTile` via `wasCelebrated`
    /// so the grid renders sticky-earned tiles consistently with the
    /// strip and detail sheet (C90.b). Default `[]` keeps preview
    /// fixtures on raw `progress.isUnlocked` rendering.
    let celebratedIDs: Set<String>
    /// 2026-12-20: the stat line at the bottom of an earned tile
    /// ("With us for 235 days") — the same sentence as in the sheet.
    let stats: [AchievementID: AchievementDetailStat]
    let onTap: (AchievementID) -> Void

    init(
        progresses: [AchievementProgress],
        celebratedIDs: Set<String> = [],
        stats: [AchievementID: AchievementDetailStat] = [:],
        onTap: @escaping (AchievementID) -> Void
    ) {
        self.progresses = progresses
        self.celebratedIDs = celebratedIDs
        self.stats = stats
        self.onTap = onTap
    }

    private let columns: [GridItem] = [
        GridItem(.flexible(), spacing: AppSpacing.md),
        GridItem(.flexible(), spacing: AppSpacing.md)
    ]

    var body: some View {
        analyticsTrackedBody
            .analyticsScreen(.achievements)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                ForEach(progresses.sortedEarnedFirst(celebratedIDs: celebratedIDs)) { progress in
                    if let entry = AchievementCatalog.entry(for: progress.id) {
                        AchievementGridTile(
                            progress: progress,
                            entry: entry,
                            wasCelebrated: celebratedIDs.contains(progress.id.rawValue),
                            stat: stats[progress.id],
                            onTap: { onTap(progress.id) }
                        )
                    }
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.md)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("home.achievementStrip.viewAll.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
#Preview("All achievements — mixed (3 unlocked / 5 locked)") {
    NavigationStack {
        AllAchievementsView(
            progresses: [
                .init(id: .newcomer, current: 1, target: 1),
                .init(id: .experimenter, current: 5, target: 5),
                .init(id: .morningPerson, current: 8, target: 20),
                .init(id: .drinkLover, current: 12, target: 20),
                .init(id: .streakKeeper, current: 6, target: 10),
                .init(id: .bigSpender, current: 30, target: 60),
                .init(id: .explorer, current: 10, target: 10),
                .init(id: .traveller, current: 1, target: 3)
            ],
            onTap: { _ in }
        )
    }
}

#Preview("All achievements — all locked") {
    NavigationStack {
        AllAchievementsView(
            progresses: AchievementCatalog.orderedIDs.map {
                .init(id: $0, current: 0, target: 10)
            },
            onTap: { _ in }
        )
    }
}

#Preview("All achievements — all unlocked") {
    NavigationStack {
        AllAchievementsView(
            progresses: AchievementCatalog.orderedIDs.map {
                .init(id: $0, current: 1, target: 1)
            },
            onTap: { _ in }
        )
    }
}
#endif

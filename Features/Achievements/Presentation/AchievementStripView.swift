import SwiftUI

/// Horizontal achievement strip on Home (C69 introduced; **C83
/// redesigned** as a horizontal scroll of all N catalog ids with
/// per-slot circular progress rings — Apple Fitness "Activity rings"
/// pattern, scaled to badges).
///
/// Design (C83)
/// ------------
///
/// 1. **All catalog ids visible**, in `AchievementCatalog.orderedIDs`
///    declaration order. Locked + unlocked render uniformly — locked
///    slots show a circular progress ring around the symbol so the
///    user can see "I'm 60% of the way to Streak Keeper" at a glance.
///    No more padding with placeholder slots.
/// 2. **Horizontal scroll** because 8 slots × ~52pt + gaps + view-all
///    chip don't fit in standard iPhone width. `ScrollView(.horizontal,
///    showsIndicators: false)` matches the Wallet / Music horizontal
///    "shelf" idiom — content peeks past the right edge to invite
///    swiping.
/// 3. **View-all chip** at the trailing position — outline circle with
///    `chevron.right` glyph. Taps trigger `onViewAllTap()`, which the
///    parent (`HomeView`) wires to a `.navigationDestination` push to
///    `AllAchievementsView` (C84).
///
/// Interaction
/// -----------
///
/// - Tap **any slot** (unlocked or locked) → `onTap(AchievementID)` →
///   parent presents `AchievementDetailSheet` (the sheet picks the
///   unlocked / locked branch from `progress.isUnlocked`).
/// - Tap **view-all chip** → `onViewAllTap()` → parent navigation push.
/// - All taps fire a light haptic.
///
/// Hosting
/// -------
///
/// Lives inside `AccountHeader`, which is pinned via
/// `safeAreaInset(.top)` in `HomeView`. The horizontal scroll's content
/// stays inside the safe-area band — no overlap with the avatar block
/// because `AccountHeader` lays the strip below the identity row.
struct AchievementStripView: View {

    /// All catalog ids in render order, with their per-id progress
    /// snapshot. Caller (`HomeViewModel.progresses`) is responsible
    /// for ordering — typically `AchievementCatalog.orderedIDs.map { ... }`
    /// to keep the catalog as the single source of truth.
    let progresses: [AchievementProgress]

    /// Set of `AchievementID.rawValue`s the user has ever been
    /// celebrated for on this device — sourced from
    /// `HomeViewModel.celebratedIDs`. Powers the C90.b "sticky
    /// earned" rendering: a slot shows the unlocked visual when
    /// either `progress.isUnlocked == true` (criteria currently met)
    /// or the id is in this set (celebrated at some point in the
    /// past, even if criteria have since slipped — typical example:
    /// `bigSpender` after the user deletes the most expensive
    /// records and lifetime spend dips below the threshold).
    ///
    /// Default `[]` keeps previews / tests / non-Home callers on
    /// the legacy "raw `progress.isUnlocked`" rendering without
    /// forcing them to thread an `UnlockEventStore` reference.
    let celebratedIDs: Set<String>

    /// Tap callback for any slot — unlocked OR locked. Carries the
    /// `AchievementID` so the parent can present the same detail
    /// sheet for both branches (the sheet inspects
    /// `progress.isUnlocked || wasCelebrated` internally).
    let onTap: @MainActor (AchievementID) -> Void

    /// Tap callback for the trailing "View all" chip. Parent pushes
    /// `AllAchievementsView` (C84).
    let onViewAllTap: @MainActor () -> Void

    init(
        progresses: [AchievementProgress],
        celebratedIDs: Set<String> = [],
        onTap: @escaping @MainActor (AchievementID) -> Void,
        onViewAllTap: @escaping @MainActor () -> Void
    ) {
        self.progresses = progresses
        self.celebratedIDs = celebratedIDs
        self.onTap = onTap
        self.onViewAllTap = onViewAllTap
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.md) {
                // C83 polish v1 + C90.b: earned badges come first
                // (live unlock OR sticky-celebrated), then locked,
                // preserving catalog declaration order within each
                // group. The user reads the earned subset
                // left-to-right at-a-glance and only scrolls past
                // them to see what else is in reach. Swift's
                // `filter` is order-preserving, so the within-group
                // sequence stays canonical.
                ForEach(progresses.sortedEarnedFirst(celebratedIDs: celebratedIDs)) { progress in
                    AchievementSlotView(
                        progress: progress,
                        entry: AchievementCatalog.entry(for: progress.id),
                        isEarned: isEarned(progress),
                        onTap: { onTap(progress.id) }
                    )
                }
                ViewAllChip(onTap: onViewAllTap)
            }
            // C83 polish v1: small leading/trailing inset inside the
            // scroll content, not on the scroll-view frame, so the
            // overscroll bounces freely against the screen edge.
            // Picked AppSpacing.md so the first slot reads "even more
            // flush-left than the avatar" (which sits at AppSpacing.lg
            // from the screen edge in AccountHeader) — a visible cue
            // that the strip is a horizontal shelf.
            .padding(.horizontal, AppSpacing.md)
        }
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(a11yLabel)
    }

    private func isEarned(_ progress: AchievementProgress) -> Bool {
        progress.isUnlocked || celebratedIDs.contains(progress.id.rawValue)
    }

    private var a11yLabel: Text {
        let unlocked = progresses.filter { isEarned($0) }.count
        let total = progresses.count
        return Text("home.achievementStrip.a11y \(unlocked) \(total)")
    }
}

// MARK: - AchievementProgress Identifiable

extension AchievementProgress: Identifiable {}

// MARK: - Sort helpers

extension Array where Element == AchievementProgress {
    /// Unlocked-first ordering used by Home strip + All Achievements
    /// full screen (C83 polish v1). Within each group (unlocked /
    /// locked) the input order is preserved — typically catalog
    /// declaration order, since `HomeViewModel.progresses` is built
    /// from `AchievementCatalog.orderedIDs.map(...)`. Swift's
    /// `filter(_:)` is documented as order-preserving, so the
    /// within-group sequence is stable.
    var sortedUnlockedFirst: [AchievementProgress] {
        filter(\.isUnlocked) + filter { !$0.isUnlocked }
    }

    /// Earned-first variant (C90.b) — treats `progress.isUnlocked
    /// || celebratedIDs.contains(id)` as "earned" and groups those
    /// items first. Used by `AchievementStripView` and
    /// `AllAchievementsView` so a sticky-celebrated achievement
    /// (e.g., `bigSpender` after the user deletes the most expensive
    /// record and live spend dips below the threshold) stays in the
    /// earned subset of the strip rather than visually demoting to
    /// the locked tail. Falls back to `sortedUnlockedFirst` when
    /// `celebratedIDs.isEmpty` for previews / tests.
    func sortedEarnedFirst(celebratedIDs: Set<String>) -> [AchievementProgress] {
        guard !celebratedIDs.isEmpty else { return sortedUnlockedFirst }
        let isEarned: (AchievementProgress) -> Bool = { progress in
            progress.isUnlocked || celebratedIDs.contains(progress.id.rawValue)
        }
        return filter(isEarned) + filter { !isEarned($0) }
    }
}

// MARK: - Single slot

/// Renders one catalog id with its current progress. Visual branches:
///
/// - **Unlocked** — filled brand-primary circle + white symbol +
///   thin white stroke ring (matches the C69 / C81 unlocked aesthetic).
/// - **Locked** — faded outline circle (`brandPrimary.opacity(0.08)`
///   fill) + tertiary-tinted symbol + circular progress ring on top.
///   The ring track is `brandPrimary.opacity(0.15)`; the filled arc
///   is `brandPrimary` at full opacity, swept clockwise from the top
///   (`rotationEffect(-90°)`) over `progress.fraction`.
/// - A small **corner pip** sits in the bottom-right of every slot
///   regardless of state (C84 polish v1): `lock.fill` for locked,
///   `medal.fill` for unlocked. Both render as a tiny disc in
///   `Color.app.background` so the pip "pops out" of the slot's
///   primary fill. The medal pip is the C84 polish v1 addition —
///   it gives unlocked slots a clear "this is an achievement"
///   marker symmetrical with the lock pip, where before only the
///   lock side was tagged. The pip uses the same shape + offset
///   for both states so the strip's silhouette stays uniform.
private struct AchievementSlotView: View {

    let progress: AchievementProgress
    let entry: AchievementCatalogEntry?
    /// True when the slot should render the unlocked visual —
    /// either because criteria are currently met (`progress.isUnlocked`)
    /// or because the user was celebrated for this id at some
    /// point in the past on this device (C90.b sticky-earned).
    /// Resolved by the parent `AchievementStripView` so the slot
    /// stays free of `UnlockEventStore` plumbing.
    let isEarned: Bool
    let onTap: () -> Void

    private let diameter: CGFloat = 52
    private let ringWidth: CGFloat = 3

    var body: some View {
        Button(action: tapAction) {
            ZStack {
                if isEarned {
                    unlockedBody
                } else {
                    lockedBody
                }
            }
            .frame(width: diameter, height: diameter)
            .overlay(alignment: .bottomTrailing) {
                cornerPip
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(a11yLabel)
        .accessibilityValue(a11yValue)
        .accessibilityAddTraits(.isButton)
    }

    private func tapAction() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        onTap()
    }

    @ViewBuilder
    private var unlockedBody: some View {
        Circle()
            .fill(Color.app.brandPrimary)
        Circle()
            .stroke(Color.white.opacity(0.55), lineWidth: 1.2)
        if let entry {
            Image(systemName: entry.symbolName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.white)
                .symbolRenderingMode(.monochrome)
        }
    }

    @ViewBuilder
    private var lockedBody: some View {
        // Soft-tinted background.
        Circle()
            .fill(Color.app.brandPrimary.opacity(0.08))
        // Ring track (full circumference, low opacity).
        Circle()
            .stroke(
                Color.app.brandPrimary.opacity(0.15),
                lineWidth: ringWidth
            )
        // Progress arc swept clockwise from 12 o'clock.
        Circle()
            .trim(from: 0, to: progress.fraction)
            .stroke(
                Color.app.brandPrimary,
                style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
            )
            .rotationEffect(.degrees(-90))
        if let entry {
            Image(systemName: entry.symbolName)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.app.textTertiary)
                .symbolRenderingMode(.monochrome)
        }
    }

    /// Bottom-right corner pip. C84 polish v1 made the pip
    /// universal — `lock.fill` for locked slots, `medal.fill` for
    /// unlocked. Same disc shape (18pt, `Color.app.background`
    /// fill) and same offset for both so the strip's silhouette
    /// reads as one uniform shelf with state-dependent decorations,
    /// not two visually different shapes. Sits inside the slot
    /// frame; the parent's `.scrollClipDisabled()` prevents
    /// clipping when the pip overshoots the bottom-right corner.
    private var cornerPip: some View {
        ZStack {
            Circle()
                .fill(Color.app.background)
                .frame(width: 18, height: 18)
            Image(systemName: isEarned ? "medal.fill" : "lock.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(pipForeground)
        }
        .offset(x: 2, y: 2)
        .accessibilityHidden(true)
    }

    /// `brandAccent` (gold) for the medal pip — celebratory, matches
    /// the unlocked tile's corner badge in `AchievementGridTile`.
    /// `textSecondary` for the lock pip — quiet "not yet" tone, no
    /// chromatic emphasis competing with the locked slot's progress
    /// ring.
    private var pipForeground: Color {
        isEarned
            ? Color.app.brandAccent
            : Color.app.textSecondary
    }

    private var a11yLabel: Text {
        if let entry {
            return Text(LocalizedStringKey(entry.titleKey))
        }
        return Text(verbatim: progress.id.rawValue)
    }

    private var a11yValue: Text {
        if isEarned {
            return Text("home.achievementStrip.unlocked.a11y")
        }
        return Text("achievement.progress.a11y \(progress.current) \(progress.target)")
    }
}

// MARK: - View-all chip

/// Trailing chip that pushes `AllAchievementsView`. Same outer
/// dimensions as a slot so the row reads as a uniform shelf — but
/// styled as an outlined "more" affordance, not a badge.
private struct ViewAllChip: View {

    let onTap: @MainActor () -> Void

    private let diameter: CGFloat = 52

    var body: some View {
        Button(action: tapAction) {
            ZStack {
                Circle()
                    .strokeBorder(
                        Color.app.borderSubtle,
                        lineWidth: 1
                    )
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.app.textSecondary)
            }
            .frame(width: diameter, height: diameter)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("home.achievementStrip.viewAll.a11y")
        .accessibilityHint("home.achievementStrip.viewAll.hint")
        .accessibilityAddTraits(.isButton)
    }

    private func tapAction() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        onTap()
    }
}

#if DEBUG
private enum AchievementStripPreviewFixtures {
    /// Mixed unlocked + locked progress fixtures, in catalog order.
    static let mixed: [AchievementProgress] = [
        AchievementProgress(id: .newcomer, current: 1, target: 1),         // unlocked
        AchievementProgress(id: .experimenter, current: 3, target: 5),     // 60%
        AchievementProgress(id: .morningPerson, current: 8, target: 20),   // 40%
        AchievementProgress(id: .drinkLover, current: 12, target: 20),     // 60%
        AchievementProgress(id: .streakKeeper, current: 6, target: 10),    // 60%
        AchievementProgress(id: .bigSpender, current: 30, target: 60),     // 50%
        AchievementProgress(id: .explorer, current: 4, target: 10),        // 40%
        AchievementProgress(id: .traveller, current: 1, target: 3),        // 33%
    ]
    static let allLocked: [AchievementProgress] = AchievementCatalog.orderedIDs
        .map { AchievementProgress(id: $0, current: 0, target: 10) }
    static let allUnlocked: [AchievementProgress] = AchievementCatalog.orderedIDs
        .map { AchievementProgress(id: $0, current: 99, target: 1) }
}

#Preview("Strip — mixed (newcomer unlocked)") {
    AchievementStripView(
        progresses: AchievementStripPreviewFixtures.mixed,
        onTap: { _ in },
        onViewAllTap: {}
    )
    .padding()
    .background(Color.app.background)
}

#Preview("Strip — all locked (zero progress)") {
    AchievementStripView(
        progresses: AchievementStripPreviewFixtures.allLocked,
        onTap: { _ in },
        onViewAllTap: {}
    )
    .padding()
    .background(Color.app.background)
}

#Preview("Strip — all unlocked") {
    AchievementStripView(
        progresses: AchievementStripPreviewFixtures.allUnlocked,
        onTap: { _ in },
        onViewAllTap: {}
    )
    .padding()
    .background(Color.app.background)
}
#endif

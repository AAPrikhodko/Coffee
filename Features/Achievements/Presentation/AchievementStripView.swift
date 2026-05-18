import SwiftUI

/// Horizontal 5-slot strip of achievement badges that lives inside
/// the Home v2 identity hero (C69 — see Home v2 plan ME2 + N1).
///
/// Design
/// ------
///
/// Apple Fitness rings inspiration: **fixed slot count (5)** so empty
/// slots act as a discoverability cue — the user sees there's more
/// to unlock without us shouting "0 / 8 achievements". 5 was picked
/// over 8 (full catalog) because:
///
/// 1. **Strip fits next to the avatar** on standard iPhone widths
///    without horizontal scroll. 8 badges would force scrolling and
///    hurt the at-a-glance contract of the hero.
/// 2. **Top-5 by tier** is what the user cares about — the rest live
///    behind the Phase 8 Achievements tab when (if) it ships.
/// 3. **Visual hierarchy** — 3 unlocked + 2 locked is a healthier
///    ratio than 6 unlocked + 2 locked for the same screen real
///    estate (over-density reduces "earned" feeling).
///
/// Sort order comes from the caller (`AchievementEvaluator.evaluate(...)`
/// already returns tier desc → unlockedAt desc → id), we just take the
/// first 5 unlocked and pad with locked placeholders.
///
/// Interaction
/// -----------
///
/// - Tap **unlocked** badge → `onUnlockedTap(Achievement)` →
///   `AchievementDetailSheet` (.medium detent).
/// - Tap **locked** placeholder → light haptic, no sheet (don't
///   teach the user how to unlock; that's the Phase 8 Achievements
///   tab job). Could pop a `.tip()` here in v2, but for C69 silent.
///
/// Collapse fade
/// -------------
///
/// `opacity` is driven from the parent so the strip fades out as
/// the identity hero collapses (C2 collapse-on-scroll, see
/// `HomeIdentityHeaderV2`). At `progress = 0` (expanded) opacity
/// = 1; at `progress = 1` (fully collapsed) opacity = 0. The
/// frame stays in the layout tree (we don't `.frame(height: 0)`)
/// so the collapsed-state vertical metrics are computed at the
/// hero level once, not driven from here.
struct AchievementStripView: View {

    /// Sorted by `AchievementEvaluator` (tier desc → unlockedAt
    /// desc → id). Strip takes the first `slotCount` unlocked
    /// and pads with locked placeholders to fill the row.
    let achievements: [Achievement]

    /// Tap callback fires only for unlocked slots. Locked slots
    /// trigger a light haptic and a brief "Locked" tip — they do
    /// not invoke this closure. (`@MainActor` because the parent
    /// drives a `@State` sheet flag from this.)
    let onUnlockedTap: @MainActor (Achievement) -> Void

    /// Number of horizontal slots. Default 5 — see type doc for
    /// the "why fixed". Exposed for future surfaces (e.g. the
    /// Phase 8 Achievements tab may want 8).
    var slotCount: Int = 5

    /// Drives the strip's opacity for the collapse-on-scroll fade.
    /// 0 = fully visible (expanded), 1 = fully hidden (collapsed).
    /// Defaults to 0 so callers that don't care about collapse
    /// (previews, future surfaces) get a fully-visible strip.
    var collapseProgress: CGFloat = 0

    var body: some View {
        let slots = buildSlots()
        HStack(spacing: AppSpacing.sm) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                slotView(slot)
            }
        }
        .opacity(Double(1 - collapseProgress))
        .allowsHitTesting(collapseProgress < 0.5)
        // Accessibility: announce "{N} of {Total} achievements
        // unlocked" once for the whole strip — VoiceOver swipes
        // through individual slots inside.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(a11yLabel)
    }

    // MARK: - Slot views

    @ViewBuilder
    private func slotView(_ slot: AchievementStripSlot) -> some View {
        switch slot {
        case .unlocked(let achievement, let entry):
            UnlockedAchievementSlot(
                achievement: achievement,
                entry: entry,
                onTap: { onUnlockedTap(achievement) }
            )
        case .locked:
            LockedAchievementSlot()
        }
    }

    // MARK: - Slot model

    /// Internal sum type the layout iterates over. Keeps the
    /// `ForEach` body branch-free at the SwiftUI level.
    private enum AchievementStripSlot {
        case unlocked(Achievement, AchievementCatalogEntry)
        case locked
    }

    private func buildSlots() -> [AchievementStripSlot] {
        var result: [AchievementStripSlot] = []
        // Take first `slotCount` unlocked that have a catalog entry.
        // (Catalog parity is tested in `AchievementEvaluatorTests`,
        // so this filter is defensive — if an evaluator emits an id
        // the catalog doesn't know we silently drop it from the
        // strip rather than crash.)
        for achievement in achievements {
            if result.count >= slotCount { break }
            if let entry = AchievementCatalog.entry(for: achievement.id) {
                result.append(.unlocked(achievement, entry))
            }
        }
        // Pad with locked placeholders.
        while result.count < slotCount {
            result.append(.locked)
        }
        return result
    }

    // MARK: - a11y

    private var a11yLabel: Text {
        let unlocked = achievements.count
        // Use multi-arg LocalizedStringKey so xcstrings can pick
        // the right plural form.
        return Text("home.achievementStrip.a11y \(unlocked) \(slotCount)")
    }
}

// MARK: - Unlocked slot

/// Brand-tinted circle with the catalog's SF Symbol, tappable.
/// Visually distinct from locked slots via:
/// - filled brand-primary background (vs faded outline).
/// - white symbol foreground (vs grey).
/// - thin brand-tinted outline ring (mirrors Apple Fitness rings).
private struct UnlockedAchievementSlot: View {

    let achievement: Achievement
    let entry: AchievementCatalogEntry
    let onTap: () -> Void

    var body: some View {
        Button(action: tapAction) {
            ZStack {
                Circle()
                    .fill(tierTint)
                Circle()
                    .stroke(Color.white.opacity(0.55), lineWidth: 1.2)
                Image(systemName: entry.symbolName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .symbolRenderingMode(.monochrome)
            }
            .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(entry.titleKey)))
        .accessibilityHint("home.achievementStrip.unlocked.hint")
        .accessibilityAddTraits(.isButton)
    }

    private func tapAction() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        onTap()
    }

    /// Tier-driven tint — epic gets a stronger shade than common, so
    /// rare achievements visually pop off the strip even before the
    /// user opens the detail sheet.
    private var tierTint: Color {
        switch achievement.tier {
        case .common: return Color.app.brandPrimary.opacity(0.55)
        case .rare:   return Color.app.brandPrimary.opacity(0.80)
        case .epic:   return Color.app.brandPrimary
        }
    }
}

// MARK: - Locked slot

/// Faded outline circle with a tiny `lock` glyph — Apple Fitness
/// "rings not closed yet" aesthetic. Tappable for the haptic + tip
/// affordance but doesn't invoke the parent's `onUnlockedTap`.
private struct LockedAchievementSlot: View {

    @State private var showTip: Bool = false

    var body: some View {
        Button(action: tapAction) {
            ZStack {
                Circle()
                    .fill(Color.app.brandPrimary.opacity(0.08))
                Circle()
                    .strokeBorder(
                        Color.app.brandPrimary.opacity(0.25),
                        lineWidth: 1,
                        antialiased: true
                    )
                Image(systemName: "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary.opacity(0.45))
            }
            .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("home.achievementStrip.locked.a11y")
        .accessibilityHint("home.achievementStrip.locked.hint")
        // Inline tip — `.popover` lighter than presenting a sheet
        // for a "just an FYI" affordance. Auto-dismisses after a
        // short delay so the user doesn't have to tap-away.
        .popover(isPresented: $showTip, arrowEdge: .top) {
            Text("home.achievementStrip.locked.tip")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)
                .presentationCompactAdaptation(.popover)
        }
    }

    private func tapAction() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        showTip = true
        // Auto-dismiss after 1.4s so users don't have to tap-away
        // a "you can't do anything" popover. Matches Apple Health
        // "metric locked" tip behaviour.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            showTip = false
        }
    }
}

#if DEBUG
#Preview("Strip — 3 unlocked + 2 locked") {
    let unlocked: [Achievement] = [
        .init(id: .traveller, tier: .epic, unlockedAt: .now.addingTimeInterval(-86_400 * 2)),
        .init(id: .streakKeeper, tier: .rare, unlockedAt: .now.addingTimeInterval(-86_400 * 5)),
        .init(id: .newcomer, tier: .common, unlockedAt: .now.addingTimeInterval(-86_400 * 10)),
    ]
    return AchievementStripView(achievements: unlocked, onUnlockedTap: { _ in })
        .padding()
}

#Preview("Strip — empty (all 5 locked)") {
    AchievementStripView(achievements: [], onUnlockedTap: { _ in })
        .padding()
}

#Preview("Strip — 5+ unlocked (truncated to 5)") {
    let unlocked: [Achievement] = AchievementID.allCases.prefix(7).map { id in
        Achievement(id: id, tier: AchievementCatalog.entry(for: id)?.tier ?? .common, unlockedAt: .now)
    }
    return AchievementStripView(achievements: unlocked, onUnlockedTap: { _ in })
        .padding()
}
#endif

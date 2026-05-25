import SwiftUI

/// Half-sheet detail card for one catalog achievement (C69 introduced;
/// C81 dropped tier chip + "Unlocked on" footer; C82 added the locked
/// branch — progress bar + motivating hint copy — so the sheet works
/// for both unlocked and locked taps once C83 routes locked taps from
/// the redesigned strip).
///
/// Layout (top → bottom)
/// ---------------------
///
/// **Unlocked** (`progress.isUnlocked == true`):
/// 1. Hero — 96pt SF Symbol on brand-primary filled circle.
/// 2. Title (rounded-semibold).
/// 3. Description.
/// 4. Optional narrative stat row ("Longest streak: 12 days", …).
///    Hidden when `stat` is nil.
///
/// **Locked** (`progress.isUnlocked == false`):
/// 1. Hero — same SF Symbol, **desaturated** (no brand fill, faded
///    outline ring + tertiary-tinted glyph). Reads "not yet" without
///    needing a separate lock badge — the colour shift carries it.
/// 2. Title.
/// 3. Description.
/// 4. Linear `ProgressView` over `progress.fraction` + count line
///    ("8 of 10").
/// 5. Hint copy — single localised line per id (`achievement.hint.*`),
///    interpolating `remaining` for the 5 ids that have a count, or
///    a fixed sentence for the 3 that don't (newcomer / drinkLover /
///    morningPerson).
///
/// Presentation
/// ------------
///
/// `.medium` detent only — the content fits comfortably in half-sheet
/// height for both branches, and locking to one detent keeps the
/// dismiss-by-drag-down gesture predictable. No CTA at the bottom:
/// tapping outside or the drag indicator dismisses. C85 (unlock
/// celebration) is a separate full-screen overlay, not a CTA here.
struct AchievementDetailSheet: View {

    let entry: AchievementCatalogEntry

    /// Pre-computed by the caller (`HomeView`) so the sheet stays
    /// free of `[Record]` / `FXSnapshot` deps. `progress.isUnlocked`
    /// drives the layout branch.
    let progress: AchievementProgress

    /// Pre-computed narrative stat for unlocked branch. `nil` is
    /// rendered as "no stat row" rather than an empty/placeholder
    /// line. Always `nil` for locked progress (callers shouldn't
    /// pass a stat for a locked achievement, but we no-op safely if
    /// they do).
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

            if progress.isUnlocked {
                if let stat {
                    statRow(stat)
                        .padding(.top, AppSpacing.sm)
                }
            } else {
                lockedFooter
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

    // MARK: - Hero

    @ViewBuilder
    private var hero: some View {
        if progress.isUnlocked {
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
        } else {
            // Locked hero: faded outline ring + tertiary-tinted
            // symbol. No separate lock badge — the colour shift
            // already reads as "not yet" (Apple Fitness pattern for
            // un-earned awards).
            ZStack {
                Circle()
                    .fill(Color.app.brandPrimary.opacity(0.08))
                    .frame(width: 96, height: 96)
                Circle()
                    .strokeBorder(
                        Color.app.brandPrimary.opacity(0.25),
                        lineWidth: 1.5
                    )
                    .frame(width: 96, height: 96)
                Image(systemName: entry.symbolName)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .symbolRenderingMode(.monochrome)
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: - Unlocked: narrative stat row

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

    // MARK: - Locked: progress bar + hint

    private var lockedFooter: some View {
        VStack(spacing: AppSpacing.sm) {
            VStack(spacing: AppSpacing.xs) {
                ProgressView(value: progress.fraction)
                    .tint(Color.app.brandPrimary)
                    .accessibilityValue(progressA11yValue)
                progressCountLine
            }

            hintText
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, AppSpacing.xl)
    }

    /// "8 of 10" — purely informational, sub-ProgressView footnote.
    /// Newcomer (target = 1) doesn't read meaningfully as "0 of 1",
    /// so we hide the count for that id and let the hint copy carry
    /// the message.
    @ViewBuilder
    private var progressCountLine: some View {
        if progress.id == .newcomer {
            EmptyView()
        } else {
            Text("achievement.progress.count \(progress.current) \(progress.target)")
                .font(.app.caption1.weight(.medium))
                .foregroundStyle(Color.app.textTertiary)
                .monospacedDigit()
        }
    }

    /// Per-id hint copy. Five ids (experimenter / streakKeeper /
    /// bigSpender / explorer / traveller) interpolate `remaining`;
    /// the other three (newcomer / drinkLover / morningPerson) use a
    /// fixed sentence — see the rationale in
    /// `AchievementProgressEvaluator` per-helper docs.
    @ViewBuilder
    private var hintText: some View {
        switch progress.id {
        case .newcomer:
            Text("achievement.hint.newcomer")
        case .experimenter:
            Text("achievement.hint.experimenter \(progress.remaining)")
        case .morningPerson:
            Text("achievement.hint.morningPerson")
        case .drinkLover:
            Text("achievement.hint.drinkLover")
        case .streakKeeper:
            Text("achievement.hint.streakKeeper \(progress.remaining)")
        case .bigSpender:
            Text("achievement.hint.bigSpender \(progress.remaining)")
        case .explorer:
            Text("achievement.hint.explorer \(progress.remaining)")
        case .traveller:
            Text("achievement.hint.traveller \(progress.remaining)")
        }
    }

    private var progressA11yValue: Text {
        Text("achievement.progress.a11y \(progress.current) \(progress.target)")
    }
}

#if DEBUG
#Preview("Detail — Unlocked (Traveller)") {
    let entry = AchievementCatalog.entry(for: .traveller)!
    return Color.app.background
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            AchievementDetailSheet(
                entry: entry,
                progress: AchievementProgress(id: .traveller, current: 4, target: 3),
                stat: .distinctCountries(4)
            )
        }
}

#Preview("Detail — Locked (Streak Keeper, 6/10)") {
    let entry = AchievementCatalog.entry(for: .streakKeeper)!
    return Color.app.background
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            AchievementDetailSheet(
                entry: entry,
                progress: AchievementProgress(id: .streakKeeper, current: 6, target: 10),
                stat: nil
            )
        }
}

#Preview("Detail — Locked (Newcomer, expired)") {
    let entry = AchievementCatalog.entry(for: .newcomer)!
    return Color.app.background
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            AchievementDetailSheet(
                entry: entry,
                progress: AchievementProgress(id: .newcomer, current: 0, target: 1),
                stat: nil
            )
        }
}
#endif

import SwiftUI

/// Half-sheet detail card for one catalog achievement (C69 introduced;
/// C81 dropped tier chip + "Unlocked on" footer; C82 added the locked
/// branch — progress bar + motivating hint copy; **C84 polish v1
/// rewrote the whole sheet** with a hero zone + body zone layout that
/// gives unlocked taps a celebratory feel and locked taps a clear
/// "almost there" cue, replacing the previous flat single-column
/// layout that felt scarce against the `.medium` detent's whitespace).
///
/// Layout (top → bottom)
/// ---------------------
///
/// **Hero zone** (240pt, full-bleed):
///
/// - **Unlocked** — diagonal `LinearGradient(brandPrimary →
///   brandSecondary)` with 5 static SF `sparkle` decorations
///   scattered across the zone (`brandAccent` + white at low
///   opacity). Centred 96pt `brandAccent` (gold) circle holding the
///   SF Symbol in `textOnBrand`, behind it a soft 150pt
///   `brandAccent.opacity(0.35)` blurred halo for chromatic glow.
///   Title under the medal in `.title2.rounded.bold` rendered in
///   `textOnBrand`. Top-trailing: status pill ("Получено" + medal
///   glyph) on a `textOnBrand`-tinted capsule so the gold pill copy
///   reads against any gradient sweep position.
/// - **Locked** — flat `surfaceRaised` background (no gradient — the
///   absence of celebration carries the "not yet"). Same 96pt outer
///   diameter but rendered as a circular progress ring: track at
///   `brandPrimary.opacity(0.15)`, arc at full `brandPrimary` swept
///   clockwise from 12 o'clock over `progress.fraction`. Inside the
///   ring, the SF Symbol in `textTertiary` (no chroma). Title in
///   `textPrimary`. Top-trailing pill: lock glyph + "X of Y" count.
///
/// **Body zone** (under hero, on `backgroundSecondary`):
///
/// 1. **Brand-voice 1-line description** — `achievement.X.sheet.description`
///    (NEW C84 polish v1 keys, distinct from the long
///    `achievements.X.description` rule copy now used on the All
///    Achievements grid tile). Poetic single sentence ("Curiosity
///    has a flavour", "Mornings, brewed by you") capturing the
///    *spirit* of the achievement, not the rule (which would
///    duplicate the tile copy) or the stat (which would duplicate
///    the card below).
/// 2. **Stat card / progress card** — capped at one card so the
///    sheet has a single visual anchor below the hero, no flat
///    "wall of text".
///    - Unlocked + `stat != nil`: brand-tinted `Capsule` with
///      `chart.line.uptrend.xyaxis` + the per-id stat sentence
///      ("Visited 11 distinct places"). Same shape as the C82
///      `statRow` — kept identical for visual continuity.
///    - Locked: rounded-rect card with `ProgressView(value:)` +
///      "X of Y" + percentage on the same row, with the per-id
///      hint sentence inline directly below — no separate "free
///      floating" hint paragraph the C82 layout had, which read as
///      a duplicate of the description.
///
/// Why no bottom CTA
/// -----------------
///
/// "Add coffee" already lives on Home as the sticky CTA, and "Share"
/// would need a properly-designed `ImageRenderer` social card to be
/// worth implementing — that's deferred to Phase 10 release prep
/// (`achievement-share-deferred-phase10`). The sheet relies on the
/// hero's visual weight + the brand-voice line + the card to feel
/// rich without filling space with a button that mostly nobody
/// would tap.
///
/// Presentation
/// ------------
///
/// `.medium` detent only — content fits in half-sheet height for
/// both branches with the redesigned hero (240pt) + body (~140pt for
/// description + card + paddings). `.presentationBackground` set to
/// `Color.app.backgroundSecondary` so the body zone has a flat sheet
/// base while the hero owns its own fill. Drag indicator visible.
/// C85 (unlock celebration) is a separate full-screen overlay, not
/// a CTA here.
struct AchievementDetailSheet: View {

    @Environment(\.bigSpenderDisplay) private var bigSpenderDisplay

    let entry: AchievementCatalogEntry

    /// Pre-computed by the caller (`HomeView`) so the sheet stays
    /// free of `[Record]` / `FXSnapshot` deps. `progress.isUnlocked`
    /// drives the layout branch alongside `wasCelebrated` (see
    /// `isEarned`).
    let progress: AchievementProgress

    /// Pre-computed narrative stat for unlocked branch. `nil` is
    /// rendered as "no stat row" rather than an empty/placeholder
    /// line. Always `nil` for locked progress (callers shouldn't
    /// pass a stat for a locked achievement, but we no-op safely if
    /// they do).
    let stat: AchievementDetailStat?

    /// `true` iff this achievement's id is in the per-user
    /// `UnlockEventStore.celebratedIDs` set — i.e., the user has
    /// already seen the C85 unlock celebration for it on this device.
    /// Combined with `progress.isUnlocked` via `isEarned` to drive
    /// the layout branch (C86 polish A1).
    ///
    /// Why this exists
    /// ---------------
    ///
    /// `newcomer` is the only achievement whose unlock rule is
    /// **transient by design** — it fires while the profile is in the
    /// 30-day welcome window, then `progress.isUnlocked` flips back
    /// to `false` on day 31 (see `phase-plan.md` § Phase 8 → "newcomer
    /// is a starter badge, not a forever-tag"). On the strip and the
    /// All Achievements grid that's the desired behaviour: newcomer
    /// quietly drops off as a "starter cue" the user has outgrown.
    ///
    /// But on the **detail sheet** it produced a UX contradiction —
    /// the user saw the C85 celebration on day 0, yet on day 31 tap
    /// on the badge would render the locked branch with a 0-of-1
    /// progress ring, like the achievement was never earned. The
    /// store's `celebratedIDs` is the single source of truth for "has
    /// the user been told they earned this?", and is the natural
    /// override here. All other ids (drinkLover, experimenter, etc.)
    /// have monotonic rules — once unlocked, `progress.isUnlocked`
    /// stays `true` — so this flag is a no-op for them and the
    /// override is safe to apply uniformly.
    ///
    /// Default `false` keeps the existing previews + any non-Home
    /// callsite at the legacy "unlock state = `progress.isUnlocked`"
    /// behaviour without forcing every preview to thread an
    /// `UnlockEventStore`.
    var wasCelebrated: Bool = false

    /// Effective "earned" state. Hero / status pill / body branch all
    /// read this, not `progress.isUnlocked` directly, so the override
    /// applies uniformly. Stays in sync with `progress.isUnlocked` for
    /// every id except newcomer past day 30 — see `wasCelebrated`
    /// doc-comment for the rationale.
    private var isEarned: Bool {
        progress.isUnlocked || wasCelebrated
    }

    @Environment(\.dismiss) private var dismiss

    private let heroHeight: CGFloat = 264
    private let medalDiameter: CGFloat = 96
    private let progressRingWidth: CGFloat = 6

    var body: some View {
        analyticsTrackedBody
            .analyticsScreen(.achievementDetail)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                    .frame(height: heroHeight)
                    .frame(maxWidth: .infinity)
                    .clipped()

                bodyZone
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.lg)
                    .padding(.bottom, AppSpacing.xl)
            }
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity)
        // 2026-12-20: tall enough for both labelled cards under the hero.
        .presentationDetents([.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.app.sheetBackgroundSecondary)
    }

    // MARK: - Hero

    @ViewBuilder
    private var hero: some View {
        if isEarned {
            unlockedHero
        } else {
            lockedHero
        }
    }

    private var unlockedHero: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color.app.brandPrimary, Color.app.brandSecondary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            sparkleDecorations

            VStack(spacing: AppSpacing.md) {
                medalArtwork
                VStack(spacing: AppSpacing.xxs) {
                    Text(LocalizedStringKey(entry.titleKey))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                    // 2026-12-20: the award's motto lives with its
                    // name, so it is never read as the condition.
                    Text(LocalizedStringKey(brandVoiceKey))
                        .font(.app.subheadline)
                        .opacity(0.8)
                }
                .foregroundStyle(Color.app.textOnBrand)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.xl)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Spacer()
                statusPillUnlocked
            }
            .padding(.top, AppSpacing.md)
            .padding(.trailing, AppSpacing.lg)
        }
    }

    private var lockedHero: some View {
        ZStack(alignment: .top) {
            // No gradient — the flat `surfaceRaised` carries the
            // "neutral, waiting" feel. Adding a tint here would
            // muddle the unlocked / locked distinction; the contrast
            // between unlocked's gradient hero and locked's flat
            // hero is the strongest at-a-glance state signal.
            Color.app.surfaceRaised

            VStack(spacing: AppSpacing.md) {
                progressRingArtwork
                VStack(spacing: AppSpacing.xxs) {
                    Text(LocalizedStringKey(entry.titleKey))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(Color.app.textPrimary)
                    Text(LocalizedStringKey(brandVoiceKey))
                        .font(.app.subheadline)
                        .foregroundStyle(Color.app.textSecondary)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.xl)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Spacer()
                statusPillLocked
            }
            .padding(.top, AppSpacing.md)
            .padding(.trailing, AppSpacing.lg)
        }
    }

    // MARK: - Hero artwork

    /// Unlocked: gold medal disc with halo glow + symbol in
    /// `textOnBrand` (auto-flips for dark-mode contrast — gold disc
    /// + cream symbol in light, gold disc + near-black symbol in
    /// dark). The blurred halo in `brandAccent.opacity(0.35)` adds
    /// a chromatic glow without being a hard shape.
    private var medalArtwork: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandAccent.opacity(0.35))
                .frame(width: 150, height: 150)
                .blur(radius: 24)
            Circle()
                .fill(Color.app.brandAccent)
                .overlay {
                    Circle()
                        .strokeBorder(
                            Color.white.opacity(0.5),
                            lineWidth: 1.5
                        )
                }
                .frame(width: medalDiameter, height: medalDiameter)
            Image(systemName: entry.symbolName)
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(Color.app.textOnBrand)
                .symbolRenderingMode(.monochrome)
        }
        .accessibilityHidden(true)
    }

    /// Locked: 96pt circular progress ring around the SF Symbol.
    /// Same visual idiom as the strip's locked slot but scaled up —
    /// the ring is the dominant element so the user can see "I'm
    /// 60% of the way there" before reading any text.
    private var progressRingArtwork: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.06))
                .frame(width: medalDiameter, height: medalDiameter)
            Circle()
                .stroke(
                    Color.app.brandPrimary.opacity(0.15),
                    lineWidth: progressRingWidth
                )
                .frame(width: medalDiameter, height: medalDiameter)
            Circle()
                .trim(from: 0, to: progress.fraction)
                .stroke(
                    Color.app.brandPrimary,
                    style: StrokeStyle(
                        lineWidth: progressRingWidth,
                        lineCap: .round
                    )
                )
                .rotationEffect(.degrees(-90))
                .frame(width: medalDiameter, height: medalDiameter)
            Image(systemName: entry.symbolName)
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(Color.app.textTertiary)
                .symbolRenderingMode(.monochrome)
        }
        .accessibilityHidden(true)
    }

    // MARK: - Sparkles (unlocked decoration)

    /// 5 static SF `sparkle` / `circle.fill` glyphs scattered across
    /// the hero zone. Coordinates are absolute offsets from the
    /// hero's centre — coarse but predictable. We deliberately don't
    /// animate (Apple's award detail uses subtle motion only on
    /// first reveal — that's what C85 unlock celebration is for; the
    /// detail sheet is read-only afterwards). All sparkles are
    /// `accessibilityHidden`.
    private var sparkleDecorations: some View {
        ZStack {
            Image(systemName: "sparkle")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Color.app.brandAccent.opacity(0.55))
                .offset(x: -110, y: -60)
            Image(systemName: "sparkle")
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(Color.app.brandAccent.opacity(0.4))
                .offset(x: 90, y: -70)
            Image(systemName: "sparkle")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.45))
                .offset(x: -90, y: 50)
            Image(systemName: "sparkle")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Color.app.brandAccent.opacity(0.5))
                .offset(x: 110, y: 40)
            Image(systemName: "circle.fill")
                .font(.system(size: 4, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.4))
                .offset(x: 60, y: -20)
        }
        .accessibilityHidden(true)
    }

    // MARK: - Status pills

    private var statusPillUnlocked: some View {
        HStack(spacing: 4) {
            Image(systemName: "medal.fill")
                .font(.system(size: 11, weight: .bold))
            Text("achievement.detail.status.earned")
                .font(.app.caption1.weight(.semibold))
        }
        .foregroundStyle(Color.app.brandAccent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color.app.textOnBrand.opacity(0.95))
        )
        .accessibilityLabel(Text("achievement.detail.status.earned"))
    }

    private var statusPillLocked: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.fill")
                .font(.system(size: 10, weight: .semibold))
            // Newcomer's count line ("0 of 1") doesn't read well —
            // hide the count for that id and let the lock glyph
            // alone carry the pill. Same suppression as the detail
            // sheet's body and the grid tile's progress block.
            if progress.id != .newcomer {
                Text("achievement.progress.count \(progress.current) \(progress.target)")
                    .font(.app.caption1.weight(.medium))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(Color.app.textSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color.app.brandPrimary.opacity(0.10))
        )
        .accessibilityLabel(progressA11yLabel)
    }

    private var progressA11yLabel: Text {
        if progress.id == .newcomer {
            return Text("achievement.detail.status.locked")
        }
        return Text("achievement.progress.a11y \(progress.current) \(progress.target)")
    }

    // MARK: - Body zone

    /// 2026-12-20: one labelled card per thing — how to earn it, then
    /// your result (earned) or your progress (not yet).
    @ViewBuilder
    private var bodyZone: some View {
        VStack(spacing: AppSpacing.md) {
            labelledCard("achievement.detail.section.condition") {
                entry.conditionText(bigSpender: bigSpenderDisplay)
                    .font(.app.body.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
            }

            if isEarned {
                if let stat {
                    labelledCard("achievement.detail.section.result") {
                        statCard(stat)
                    }
                }
            } else {
                labelledCard("achievement.detail.section.progress") {
                    progressCard
                }
            }
        }
    }

    private func labelledCard(
        _ titleKey: LocalizedStringKey,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(titleKey)
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            content()
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.app.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.app.borderSubtle, lineWidth: 0.5)
        }
    }

    /// Per-id sheet description key (NEW C84 polish v1). Distinct
    /// from `entry.descriptionKey` (= `achievements.X.description`)
    /// which now stays on the All Achievements grid tile carrying
    /// the long "Awarded for X" rule copy. The sheet shows the
    /// poetic 1-line "spirit" sentence so the user gets a different
    /// flavour of copy on each surface — avoids the C82 issue where
    /// description + hint duplicated each other on the locked sheet.
    private var brandVoiceKey: String {
        switch progress.id {
        case .newcomer:      return "achievement.newcomer.sheet.description"
        case .experimenter:  return "achievement.experimenter.sheet.description"
        case .morningPerson: return "achievement.morningPerson.sheet.description"
        case .afternoonPerson: return "achievement.afternoonPerson.sheet.description"
        case .eveningPerson: return "achievement.eveningPerson.sheet.description"
        case .drinkLover:    return "achievement.drinkLover.sheet.description"
        case .streakKeeper:  return "achievement.streakKeeper.sheet.description"
        case .bigSpender:    return "achievement.bigSpender.sheet.description"
        case .explorer:      return "achievement.explorer.sheet.description"
        case .traveller:     return "achievement.traveller.sheet.description"
        }
    }

    // MARK: - Unlocked: stat card

    /// Brand-tinted capsule with chart-tick icon + per-id stat
    /// sentence. Identical visual to the C82 `statRow` design —
    /// kept on purpose, so users who already learned to recognise
    /// the unlocked-stat pill don't have to relearn it.
    @ViewBuilder
    private func statCard(_ stat: AchievementDetailStat) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.app.body.weight(.semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
            statText(stat)
                .font(.app.body.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.leading)
        }
    }

    /// Per-stat `Text` builder — kept as `switch` (not a string-key
    /// table on the value type) so xcstrings auto-extraction sees
    /// each literal and emits the correct multi-arg key shape.
    private func statText(_ stat: AchievementDetailStat) -> Text {
        stat.text
    }

    // MARK: - Locked: progress card

    /// Locked-state card replaces the C82 layout's free-floating
    /// `ProgressView` + count line + hint paragraph. Stacking those
    /// elements inside one rounded-rect card gives the body zone a
    /// single visual anchor (matching the unlocked branch's stat
    /// pill) and consolidates the "where you are + what's next"
    /// message — no more two-paragraph repetition with the
    /// description.
    private var progressCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(alignment: .center, spacing: AppSpacing.sm) {
                ProgressView(value: progress.fraction)
                    .tint(Color.app.brandPrimary)
                    .accessibilityValue(
                        Text("achievement.progress.a11y \(progress.current) \(progress.target)")
                    )
                Text(percentLabel)
                    .font(.app.caption1.weight(.semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .monospacedDigit()
            }

            hintText
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Integer percentage for the locked card's progress label.
    /// Multiplied by 100 + clamped to 100 (newcomer locked has
    /// fraction = 0, an "expired" achievement reads "0%" which is
    /// honest — the user genuinely missed the 30-day window).
    private var percentLabel: String {
        let pct = Int((progress.fraction * 100).rounded())
        return "\(min(max(pct, 0), 100))%"
    }

    /// Per-id hint copy — same ids and same `achievement.hint.X`
    /// keys as the C82 detail sheet, just rendered inline inside
    /// the progress card instead of as a separate paragraph below
    /// the bar. Keeps the existing pluralised translations from
    /// C82 — no l10n churn.
    @ViewBuilder
    private var hintText: some View {
        switch progress.id {
        case .newcomer:
            // Never locked since C112.
            EmptyView()
        case .experimenter:
            Text("achievement.hint.experimenter \(progress.remaining)")
        case .morningPerson:
            Text("achievement.hint.morningPerson \(progress.remaining)")
        case .afternoonPerson:
            Text("achievement.hint.afternoonPerson \(progress.remaining)")
        case .eveningPerson:
            Text("achievement.hint.eveningPerson \(progress.remaining)")
        case .drinkLover:
            Text("achievement.hint.drinkLover \(progress.remaining)")
        case .streakKeeper:
            Text("achievement.hint.streakKeeper \(progress.remaining)")
        case .bigSpender:
            Text("achievement.hint.bigSpender.amount \(bigSpenderDisplay.formatted(anchorAmount: Decimal(progress.remaining)))")
        case .explorer:
            Text("achievement.hint.explorer \(progress.remaining)")
        case .traveller:
            Text("achievement.hint.traveller \(progress.remaining)")
        }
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

#Preview("Detail — Unlocked (Newcomer, no stat)") {
    let entry = AchievementCatalog.entry(for: .newcomer)!
    return Color.app.background
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            AchievementDetailSheet(
                entry: entry,
                progress: AchievementProgress(id: .newcomer, current: 1, target: 1),
                stat: .daysSinceJoined(3)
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

extension AchievementDetailStat {
    /// The stat sentence — the sheet's capsule and (2026-12-20) the
    /// bottom line of an earned tile on the Awards screen. A `switch`
    /// so xcstrings extraction sees each literal.
    var text: Text {
        switch self {
        case .daysSinceJoined(let days):
            Text("achievement.detail.stat.newcomer \(days)")
        case .distinctDrinkTypes(let count):
            Text("achievement.detail.stat.experimenter \(count)")
        case .timeOfDayCups(let id, let count):
            switch id {
            case .afternoonPerson: Text("achievement.detail.stat.afternoonPerson \(count)")
            case .eveningPerson:   Text("achievement.detail.stat.eveningPerson \(count)")
            default:               Text("achievement.detail.stat.morningPerson \(count)")
            }
        case .drinkLoverShare(let count, let percent):
            // Two keys, so the cups can be pluralised on their own.
            Text("achievement.detail.stat.drinkLover.cups \(count)")
                + Text(verbatim: " · ")
                + Text("achievement.detail.stat.drinkLover.share \(percent)")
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

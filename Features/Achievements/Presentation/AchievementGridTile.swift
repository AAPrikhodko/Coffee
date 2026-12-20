import SwiftUI

/// One cell of the All Achievements 2-column grid (C84).
///
/// Both unlocked and locked tiles share the same vertical info
/// rhythm so the grid reads as one coherent shelf rather than two
/// visual modes:
///
/// ```
/// ┌──────────────────────────┐
/// │ [chip]            [badge]│   40×40 icon-chip top-leading,
/// │                          │   corner badge top-trailing
/// │ Title                    │   (medal.fill if unlocked,
/// │                          │   lock.fill if locked)
/// │ Description (≤3 lines)   │
/// │                          │
/// │                          │
/// │ ──────────── progress    │   thin track + count line
/// │ 8 of 10                  │   (locked tiles only — unlocked tiles
/// └──────────────────────────┘   leave the slot empty so the row's
///                                tallest tile drives the height)
/// ```
///
/// Visual modes (C84 polish v1 changed the icon treatment — see
/// "Icon-chip" below; before, the SF Symbol drew naked on top of
/// the gradient, which had two compounding issues: (a) intrinsic
/// SF Symbol bounding boxes vary per glyph so the title row didn't
/// align across tiles, (b) gold-on-cream-gradient washed out in
/// dark mode because `brandAccent` and the dark-mode `brandPrimary`
/// flip both sit in similar luminance bands):
///
/// - **Unlocked** — diagonal gradient `brandPrimary → brandSecondary`
///   (espresso → cinnamon, the two warm browns of the palette),
///   icon-chip 40×40 with a `Color.white.opacity(0.18)` glass fill
///   that auto-flips to `Color.black.opacity(0.18)` via
///   `Color.primary` mix in dark mode, SF Symbol in `textOnBrand`
///   (auto-flips: cream-on-espresso in light, near-black-on-cream
///   in dark — stable contrast both modes), `medal.fill` corner
///   badge in `brandAccent` (gold) on a tiny `textOnBrand`-tinted
///   disc so the medal pip reads against any gradient sweep.
/// - **Locked** — flat `surfaceRaised` background with a subtle
///   `borderSubtle` hairline outline (matches the rest of the app's
///   "card on warm paper" rhythm); icon-chip 40×40 with
///   `brandPrimary.opacity(0.08)` paper-tinted fill so the chip
///   reads as a soft anchor; SF Symbol in `textTertiary`
///   (desaturated, no chroma); `textPrimary` title + `textSecondary`
///   description; a custom thin progress track (`brandPrimary` fill
///   over `brandPrimary.opacity(0.15)` track) and a "X of Y" count
///   line in `textTertiary` monospaced; `lock.fill` corner badge in
///   `textTertiary`.
///
/// **Icon-chip** (C84 polish v1) — fixed-dimension 40×40 container
/// behind the SF Symbol. Two jobs in one component:
///
/// 1. **Alignment** — every tile has a 40×40 icon row regardless of
///    which symbol fills it (`airplane` is wider than `flame.fill`,
///    `mappin.and.ellipse` is taller than `creditcard.fill` — the
///    chip frame absorbs all of that), so the title row beneath
///    starts at the same Y across every tile.
/// 2. **Dark-mode contrast** — the chip's tinted fill isolates the
///    SF Symbol from the gradient/surface behind it, so the icon
///    glyph never has to fight the dark-mode `brandPrimary` cream
///    luminance. Apple Wallet card icons + iOS Settings rows use
///    the same backplate idiom for the same reason.
///
/// Why a custom track instead of `ProgressView` (used in the detail
/// sheet)
/// -------------------------------------------------------------
///
/// The detail sheet uses `ProgressView(value:)` with `.tint` because
/// it has horizontal room to breathe and the system bar's default
/// height (~4pt) reads correctly there. In a tile, the bar competes
/// for vertical real estate with title + description + count line —
/// a 2pt-tall capsule reads as a precise instrument rather than a
/// system control, which is what we want at this density. The
/// `Capsule` over `RoundedRectangle` keeps the cap rounded at any
/// fraction (0%, 100%, in-between) without the `.continuous` corner
/// quirk that bites `ProgressView` at extreme widths.
struct AchievementGridTile: View {

    @Environment(\.bigSpenderDisplay) private var bigSpenderDisplay

    let progress: AchievementProgress
    let entry: AchievementCatalogEntry
    /// Whether this id was ever celebrated for the active user
    /// (sourced from `HomeViewModel.celebratedIDs`). Combined with
    /// `progress.isUnlocked` via `isEarned` to drive every "earned
    /// vs locked" branch in the tile (gradient, icon colour, badge
    /// glyph, progress block visibility). C90.b: keeps the tile
    /// visually consistent with `AchievementDetailSheet` when the
    /// user has earned a non-monotonic achievement (e.g.
    /// `bigSpender`) and live criteria have since slipped — the
    /// detail sheet was already sticky-earned, the tile and
    /// `AchievementStripView` are now too.
    let wasCelebrated: Bool
    /// 2026-12-20: fills the earned tile's empty bottom.
    let stat: AchievementDetailStat?
    let onTap: () -> Void

    init(
        progress: AchievementProgress,
        entry: AchievementCatalogEntry,
        wasCelebrated: Bool = false,
        stat: AchievementDetailStat? = nil,
        onTap: @escaping () -> Void
    ) {
        self.progress = progress
        self.entry = entry
        self.wasCelebrated = wasCelebrated
        self.stat = stat
        self.onTap = onTap
    }

    /// Single source of truth for "renders as earned" within the
    /// tile body. Mirrors `AchievementDetailSheet.isEarned` so a
    /// tile and its tap-to-open detail sheet always agree on the
    /// visual branch.
    private var isEarned: Bool {
        progress.isUnlocked || wasCelebrated
    }

    /// Min height keeps a row's two tiles visually aligned even when
    /// one has a long localised title (RU "Поклонник напитка" wraps
    /// to 2 lines while EN "Drink devotee" stays on 1) or one is
    /// locked (extra progress block) and the other unlocked.
    /// 188pt accommodates: 28pt icon row + 8pt + 2-line title +
    /// xs gap + 3-line caption + spacer + xs gap + 2pt bar +
    /// 12pt count line + AppSpacing.md vertical padding × 2.
    private let minTileHeight: CGFloat = 188

    var body: some View {
        Button(action: onTap) {
            content
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("achievement.grid.tile.a11yHint"))
    }

    private var descriptionText: Text {
        entry.conditionText(bigSpender: bigSpenderDisplay)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            iconRow
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(LocalizedStringKey(entry.titleKey))
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(titleColor)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                descriptionText
                    .font(.app.caption1)
                    .foregroundStyle(descriptionColor)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !isEarned {
                progressBlock
            } else if let stat {
                statLine(stat)
            }
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, minHeight: minTileHeight, alignment: .topLeading)
        .background(background)
        .overlay(borderOverlay)
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Icon row

    /// Fixed-dimension chip + corner badge. The chip is 40×40 with a
    /// state-dependent backplate fill (see file-header). The HStack
    /// pins the chip to the leading edge and the badge to the
    /// trailing — both at the SAME y-anchor (`alignment: .top`)
    /// so a 22pt symbol inside the 40pt chip and an 18pt corner
    /// badge appear on the same horizontal axis even when the chip
    /// is taller than the badge intrinsic size.
    @ViewBuilder
    private var iconRow: some View {
        HStack(alignment: .top, spacing: 0) {
            iconChip
            Spacer(minLength: 0)
            cornerBadge
        }
    }

    @ViewBuilder
    private var iconChip: some View {
        if isEarned {
            // 2026-12-20: the sheet's gold medal in small — gold disc,
            // light rim, the symbol in on-brand ink.
            ZStack {
                Circle()
                    .fill(Color.app.brandAccent)
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
                    }
                    .frame(width: 40, height: 40)
                Image(systemName: entry.symbolName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.app.textOnBrand)
                    .symbolRenderingMode(.monochrome)
                    .accessibilityHidden(true)
            }
        } else {
            lockedChip
        }
    }

    private var lockedChip: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(iconChipFill)
                .frame(width: 40, height: 40)
            Image(systemName: entry.symbolName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(iconColor)
                .symbolRenderingMode(.monochrome)
                .accessibilityHidden(true)
        }
    }

    /// `medal.fill` for unlocked, `lock.fill` for locked. C84 polish
    /// v1 swapped `checkmark.seal.fill` → `medal.fill` so the
    /// "you've earned this" semantics are unambiguous and consistent
    /// with the Home strip's unlocked corner pip. The medal is
    /// tinted `brandAccent` (gold) on a tiny `textOnBrand`-coloured
    /// disc — the disc gives the gold a stable backplate so it reads
    /// in dark mode where `brandAccent` and the gradient's `cream`
    /// flip can blend luminance-wise.
    @ViewBuilder
    private var cornerBadge: some View {
        if isEarned {
            ZStack {
                Circle()
                    .fill(Color.app.textOnBrand)
                    .frame(width: 22, height: 22)
                Image(systemName: "medal.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.app.brandAccent)
                    .symbolRenderingMode(.monochrome)
            }
            .accessibilityHidden(true)
        } else {
            Image(systemName: "lock.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.app.textTertiary)
                .symbolRenderingMode(.monochrome)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Stat (earned only)

    /// The sheet's stat sentence, in the tile's on-brand ink.
    private func statLine(_ stat: AchievementDetailStat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.app.caption2.weight(.semibold))
                .accessibilityHidden(true)
            stat.text
                .font(.app.caption1.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.app.textOnBrand)
    }

    // MARK: - Progress (locked only)

    private var progressBlock: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            // Custom 2pt capsule track — see file-header rationale for
            // why we don't reach for `ProgressView` at this density.
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.app.brandPrimary.opacity(0.15))
                    Capsule()
                        .fill(Color.app.brandPrimary)
                        .frame(width: max(2, proxy.size.width * progress.fraction))
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
            // Newcomer's "0 of 1" reads weirdly — the detail sheet
            // hides the count for that id and lets hint copy carry
            // the message. The grid tile does the same: title +
            // description already say everything, and the bar at
            // 0% / 100% communicates the binary state on its own.
            if progress.id != .newcomer {
                Text("achievement.progress.count \(progress.current) \(progress.target)")
                    .font(.app.caption2.weight(.medium))
                    .foregroundStyle(Color.app.textTertiary)
                    .monospacedDigit()
                    .accessibilityValue(
                        Text("achievement.progress.a11y \(progress.current) \(progress.target)")
                    )
            }
        }
    }

    // MARK: - Style

    @ViewBuilder
    private var background: some View {
        if isEarned {
            // Diagonal warm-brown gradient — a single solid brand
            // colour reads flat against the rest of the warm-paper
            // palette; the cinnamon → espresso sweep gives the tile
            // a "polished surface" feel that matches Apple Fitness
            // ring tiles without borrowing any of their chroma.
            LinearGradient(
                colors: [Color.app.brandPrimary, Color.app.brandSecondary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            Color.app.surfaceRaised
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if isEarned {
            EmptyView()
        } else {
            // Locked tiles get a 0.5pt borderSubtle hairline so they
            // read as a "card on paper" rather than a flat panel.
            // Unlocked tiles' gradient already provides enough
            // chromatic edge — an outline would muddy it.
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.app.borderSubtle, lineWidth: 0.5)
        }
    }

    /// SF Symbol foreground inside the icon-chip. C84 polish v1
    /// flipped unlocked from `brandAccent` (gold) to `textOnBrand`
    /// (auto-flips: cream-on-espresso in light, near-black-on-cream
    /// in dark) so the icon contrast holds in both schemes — the
    /// gold variant of `brandAccent` sits in similar luminance to
    /// the dark-mode `brandPrimary` cream-flip and washed out
    /// previously.
    private var iconColor: Color {
        isEarned ? Color.app.textOnBrand : Color.app.textTertiary
    }

    /// Backplate fill of the 40×40 icon-chip. Glass-tinted on the
    /// brand gradient (unlocked) so the icon glyph has a stable
    /// container against any sweep position; paper-tinted on the
    /// `surfaceRaised` panel (locked) so the chip reads as a soft
    /// anchor, not an island.
    private var iconChipFill: Color {
        isEarned
            ? Color.white.opacity(0.18)
            : Color.app.brandPrimary.opacity(0.08)
    }

    private var titleColor: Color {
        isEarned ? Color.app.textOnBrand : Color.app.textPrimary
    }

    private var descriptionColor: Color {
        isEarned
            ? Color.app.textOnBrand.opacity(0.78)
            : Color.app.textSecondary
    }
}

#if DEBUG
#Preview("Grid tile — Unlocked (Newcomer)") {
    AchievementGridTile(
        progress: .init(id: .newcomer, current: 1, target: 1),
        entry: AchievementCatalog.entry(for: .newcomer)!,
        onTap: {}
    )
    .padding(AppSpacing.lg)
    .frame(width: 200)
    .background(Color.app.backgroundSecondary)
}

#Preview("Grid tile — Locked (Streak Keeper, 6/10)") {
    AchievementGridTile(
        progress: .init(id: .streakKeeper, current: 6, target: 10),
        entry: AchievementCatalog.entry(for: .streakKeeper)!,
        onTap: {}
    )
    .padding(AppSpacing.lg)
    .frame(width: 200)
    .background(Color.app.backgroundSecondary)
}

#Preview("Grid tile — Locked (Newcomer expired)") {
    // Edge case: target = 1, count line suppressed, progress 0%.
    AchievementGridTile(
        progress: .init(id: .newcomer, current: 0, target: 1),
        entry: AchievementCatalog.entry(for: .newcomer)!,
        onTap: {}
    )
    .padding(AppSpacing.lg)
    .frame(width: 200)
    .background(Color.app.backgroundSecondary)
}
#endif

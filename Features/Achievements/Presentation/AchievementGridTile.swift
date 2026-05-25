import SwiftUI

/// One cell of the All Achievements 2-column grid (C84).
///
/// Both unlocked and locked tiles share the same vertical info
/// rhythm so the grid reads as one coherent shelf rather than two
/// visual modes:
///
/// ```
/// ┌──────────────────────────┐
/// │ [icon]            [badge]│   icon top-leading, corner badge
/// │                          │   (checkmark.seal.fill if unlocked,
/// │ Title                    │   lock.fill if locked)
/// │                          │
/// │ Description (≤3 lines)   │
/// │                          │
/// │                          │
/// │ ──────────── progress    │   thin track + count line
/// │ 8 of 10                  │   (locked tiles only — unlocked tiles
/// └──────────────────────────┘   leave the slot empty so the row's
///                                tallest tile drives the height)
/// ```
///
/// Visual modes:
///
/// - **Unlocked** — diagonal gradient `brandPrimary → brandSecondary`
///   (espresso → cinnamon, the two warm browns of the palette),
///   `brandAccent` (gold) for the SF Symbol so the icon pops as a
///   celebration cue, `textOnBrand` for title + description copy,
///   `checkmark.seal.fill` corner badge in `brandAccent`.
/// - **Locked** — flat `surfaceRaised` background with a subtle
///   `borderSubtle` hairline outline (matches the rest of the app's
///   "card on warm paper" rhythm); SF Symbol in `textTertiary`
///   (desaturated, no chroma); `textPrimary` title + `textSecondary`
///   description; a custom thin progress track (`brandPrimary` fill
///   over `brandPrimary.opacity(0.15)` track) and a "X of Y" count
///   line in `textTertiary` monospaced.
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

    let progress: AchievementProgress
    let entry: AchievementCatalogEntry
    let onTap: () -> Void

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

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            iconRow
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(LocalizedStringKey(entry.titleKey))
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(titleColor)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(LocalizedStringKey(entry.descriptionKey))
                    .font(.app.caption1)
                    .foregroundStyle(descriptionColor)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !progress.isUnlocked {
                progressBlock
            }
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, minHeight: minTileHeight, alignment: .topLeading)
        .background(background)
        .overlay(borderOverlay)
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Icon row

    @ViewBuilder
    private var iconRow: some View {
        HStack(alignment: .top, spacing: 0) {
            Image(systemName: entry.symbolName)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(iconColor)
                .symbolRenderingMode(.monochrome)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            cornerBadge
        }
    }

    @ViewBuilder
    private var cornerBadge: some View {
        if progress.isUnlocked {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandAccent)
                .symbolRenderingMode(.monochrome)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "lock.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.app.textTertiary)
                .symbolRenderingMode(.monochrome)
                .accessibilityHidden(true)
        }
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
        if progress.isUnlocked {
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
        if progress.isUnlocked {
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

    private var iconColor: Color {
        progress.isUnlocked ? Color.app.brandAccent : Color.app.textTertiary
    }

    private var titleColor: Color {
        progress.isUnlocked ? Color.app.textOnBrand : Color.app.textPrimary
    }

    private var descriptionColor: Color {
        progress.isUnlocked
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

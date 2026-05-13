import SwiftUI

/// Floating "Geo Stats" pill shown at the top of the GeoMap tab
/// (C63 — D30: "floating mini-card top-center, tap → отдельный
/// bottom sheet `.medium`").
///
/// Why at-a-glance content (icon + number ×3) instead of a static label
/// ---------------------------------------------------------------------
///
/// Legacy `StatsOverlayView` used a collapsed state with the
/// literal text "📊 Geo Stats" and a chevron. The label was 100%
/// affordance and 0% information — the user had to tap to see any
/// number.
///
/// We instead lift the three headline counters straight into the
/// pill (`cup.and.saucer.fill 24 · mappin 5 · globe 3`). The
/// chevron stays on the trailing edge so the tap affordance is
/// preserved, but the user gets value at glance without ever
/// opening the sheet — same idea Apple Health uses for the three-
/// ring summary tile.
///
/// Why anti-pattern (6) cleanup matters here
/// -----------------------------------------
///
/// Legacy mixed emoji glyphs (`☕🏙️🌍❤️`) into the label. Emoji
/// renders wildly differently across iOS versions (especially
/// `🏙️` which on some renders is a faded skyline), they don't
/// honour the tab's tint, and they dodge `AppPalette` entirely.
/// SF Symbols + `AppPalette.brandPrimary` keep the pill on the
/// brand colour ramp and Dynamic-Type aware out of the box.
///
/// Empty-state policy
/// ------------------
///
/// The overlay is **conditionally hidden** by the parent when
/// `stats.totalCups == 0` (`GeoMapTabView` short-circuits before
/// constructing the pill). Showing "0 cups · 0 cities · 0
/// countries" hits the wrong tone for an empty state — D36's
/// promo card lands in C65 and replaces the overlay surface in
/// the empty branch.
struct StatsOverlayPill: View {

    /// Pre-computed counters (read off `GeoMapTabViewModel.stats`).
    /// Pure-data input — the pill doesn't talk to the VM directly so
    /// it stays previewable in isolation.
    let stats: GeoMapStats

    /// Tap handler. Wired in `GeoMapTabView` to
    /// `viewModel.presentStatsSheet()`.
    let onTap: () -> Void

    var body: some View {
        Button(action: handleTap) {
            HStack(spacing: AppSpacing.md) {
                stat(symbolName: "cup.and.saucer.fill", value: stats.totalCups)
                pillDivider
                stat(symbolName: "mappin", value: stats.uniqueCities)
                pillDivider
                stat(symbolName: "globe", value: stats.uniqueCountries)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .padding(.leading, AppSpacing.xxs)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .stroke(Color.app.borderSubtle.opacity(0.6), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.10), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("geoMap.stats.overlay.a11y.hint")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Building blocks

    /// One icon-number stat token. Layout: 14pt SF Symbol then a
    /// monospaced-digit number — `monospacedDigit` keeps the pill
    /// width stable as the count ticks up (otherwise `1` → `11`
    /// would shimmy the whole pill).
    private func stat(symbolName: String, value: Int) -> some View {
        HStack(spacing: AppSpacing.xxs) {
            Image(systemName: symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
            Text(value, format: .number)
                .font(.app.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
        }
    }

    /// Hairline 1×12pt vertical divider between stat tokens.
    /// `Capsule().fill` instead of `Divider()` because `Divider`
    /// hard-codes the system separator colour and wants a parent
    /// `HStack` to be wider than its content; an explicit shape
    /// keeps the colour on `borderSubtle` and the height pinned.
    private var pillDivider: some View {
        Capsule()
            .fill(Color.app.borderSubtle.opacity(0.7))
            .frame(width: 1, height: 12)
    }

    // MARK: - Tap

    private func handleTap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onTap()
    }

    // MARK: - A11y

    /// Single composed label so VoiceOver reads the whole pill in
    /// one breath ("Geo stats: 24 cups, 5 cities, 3 countries")
    /// instead of stepping through three separate icon labels.
    private var accessibilityLabel: Text {
        Text(
            "geoMap.stats.overlay.a11y \(stats.totalCups) \(stats.uniqueCities) \(stats.uniqueCountries)"
        )
    }
}

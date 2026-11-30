import SwiftUI

/// Floating "Geo Stats" pill shown at the top of the GeoMap tab
/// (C63 — D30: "floating mini-card top-center, tap → отдельный
/// bottom sheet `.medium`").
///
/// What this pill shows (C64 polish v2)
/// ------------------------------------
///
/// Two stat tokens — `building.2 cities · globe countries` — and
/// a chevron. The "cups" token is **gone**: the GeoStats sheet
/// hero already places cups in the same icon-number-label idiom
/// as cities + countries (C64 polish v2 hero block), and putting
/// it on the pill duplicated the same number on two surfaces a
/// user can see simultaneously. Cups is also the "least
/// geographic" of the three counters — its natural home is the
/// Charts hero / Home insights, not a *geo* overlay.
///
/// Why `building.2` (and not `mappin`)
/// -----------------------------------
///
/// Polish v1 used `mappin` for cities. The ChartsTab donut hub
/// already uses `building.2` as the canonical cities glyph, and
/// the GeoStats sheet now mirrors that. Aligning the pill on
/// `building.2` means a user who has seen cities anywhere in the
/// app immediately recognises the icon here too — single
/// visual token per dimension across the whole product.
///
/// Number rolls (`OdometerNumber`)
/// -------------------------------
///
/// Each number is rendered through `OdometerNumber`. When a fresh
/// AddRecord lands and the live records-stream pushes a new
/// snapshot to the VM, only the digit cell that changed rolls —
/// not the whole pill text. Same idiom Apple Wallet uses for the
/// "purchases this month" tile.
///
/// Empty-state policy (C64 polish v2 — Q4)
/// ---------------------------------------
///
/// The pill is **always visible**, even when both counters are
/// `0`. Showing "0 · 0" is honest and keeps the entry-point to
/// the GeoStats sheet discoverable: the user taps it and the
/// sheet's empty-state copy explains what will populate the
/// surface as they log coffees with locations. Hiding the pill
/// at zero would have let the GeoStats surface go silent
/// entirely — bad for first-time onboarding.
struct StatsOverlayPill: View {

    /// One icon-number token of the pill.
    struct Token {
        let symbolName: String
        let value: Int
    }

    /// Pure-data input — the pill doesn't talk to the VM directly so
    /// it stays previewable in isolation.
    let tokens: [Token]
    let accessibilityLabel: Text
    let accessibilityHint: LocalizedStringKey

    /// Tap handler.
    let onTap: () -> Void

    init(
        tokens: [Token],
        accessibilityLabel: Text,
        accessibilityHint: LocalizedStringKey,
        onTap: @escaping () -> Void
    ) {
        self.tokens = tokens
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityHint = accessibilityHint
        self.onTap = onTap
    }

    /// Pins mode: cities and countries (read off `GeoMapTabViewModel.stats`).
    init(stats: GeoMapStats, onTap: @escaping () -> Void) {
        self.init(
            tokens: [
                Token(symbolName: "building.2", value: stats.uniqueCities),
                Token(symbolName: "globe", value: stats.uniqueCountries)
            ],
            accessibilityLabel: Text("geoMap.stats.overlay.a11y \(stats.uniqueCities) \(stats.uniqueCountries)"),
            accessibilityHint: "geoMap.stats.overlay.a11y.hint",
            onTap: onTap
        )
    }

    var body: some View {
        Button(action: handleTap) {
            HStack(spacing: AppSpacing.md) {
                ForEach(Array(tokens.enumerated()), id: \.offset) { index, token in
                    if index > 0 { pillDivider }
                    stat(symbolName: token.symbolName, value: token.value)
                }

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
        .accessibilityHint(accessibilityHint)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Building blocks

    /// One icon-number stat token. Layout: 13pt SF Symbol then an
    /// `OdometerNumber` reel — the reel keeps the pill width stable
    /// thanks to its `monospacedDigit()` cells, and rolls per-digit
    /// when the count changes from a live VM update.
    private func stat(symbolName: String, value: Int) -> some View {
        HStack(spacing: AppSpacing.xxs) {
            Image(systemName: symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
            OdometerNumber(
                value: value,
                font: .app.subheadline,
                weight: .semibold,
                foregroundStyle: Color.app.textPrimary,
                appearDuration: 0.45
            )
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
}

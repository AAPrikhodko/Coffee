import SwiftUI

/// Drill-down placeholder used by `SettingsTabView` for sections that
/// land in subsequent C-checkpoints (C74–C79). Each call-site is
/// replaced wholesale by the real screen as that checkpoint closes;
/// **this file is deleted once all 7 Settings sections ship.**
///
/// Showing a friendly "Coming soon" page rather than a disabled row
/// preserves the shape of the agreed Settings spec from day one — the
/// user can validate sectioning and row order in C73 smoke without
/// waiting for C74–C79 to materialise. The checkpoint badge in the
/// corner makes it explicit which session will replace the placeholder
/// (purely visual hint for the dev/manual smoke loop, **not** shown
/// to release users — `#if DEBUG`).
struct SettingsComingSoonView: View {

    let navigationTitleKey: LocalizedStringKey
    /// E.g. "C74". Rendered as a small caption-2 chip in DEBUG builds
    /// so the manual smoke loop can read off "ah, this is the C74
    /// destination". Hidden in RELEASE.
    let checkpoint: String

    var body: some View {
        ZStack(alignment: .bottom) {
            EmptyState(
                "settings.comingSoon.title",
                description: "settings.comingSoon.description",
                icon: .sparkle
            )
            .background(Color.app.background.ignoresSafeArea())

            #if DEBUG
            checkpointBadge
                .padding(.bottom, AppSpacing.lg)
            #endif
        }
        .navigationTitle(navigationTitleKey)
        .navigationBarTitleDisplayMode(.inline)
    }

    #if DEBUG
    private var checkpointBadge: some View {
        Text(verbatim: checkpoint)
            .font(.app.caption2.monospaced())
            .foregroundStyle(Color.app.textTertiary)
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, AppSpacing.xxs)
            .background(AppShape.sm.fill(Color.app.surfaceRaised))
            .overlay(AppShape.sm.stroke(Color.app.borderSubtle, lineWidth: 0.5))
    }
    #endif
}

#if DEBUG
#Preview {
    NavigationStack {
        SettingsComingSoonView(
            navigationTitleKey: "settings.account.row",
            checkpoint: "C74"
        )
    }
}
#endif

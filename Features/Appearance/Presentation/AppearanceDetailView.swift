import SwiftUI

/// Settings → Appearance → Theme drill-down (C75).
///
/// Three-row picker (System · Light · Dark) with Apple Settings.app
/// "checkmark right" radio idiom. Tap commits immediately —
/// `@AppStorage("appTheme")` is the single source of truth, written
/// here and read by `RootView` to apply `.preferredColorScheme(_:)`.
/// SwiftUI then re-renders the whole tree with the new palette
/// without any manual propagation.
///
/// Layout mirrors `AccountDetailView` (C74): scroll surface on
/// `backgroundSecondary`, one section in the same coffee-pill
/// chrome (`AppShape.lg` + `surfaceRaised` + `borderSubtle` 0.5pt
/// stroke + `appShadow(.soft)`), inset hairline divider between
/// rows. Card chrome is inlined here — extract to a shared helper
/// once C76/C77 confirm the third or fourth call-site of the
/// recipe (currently this is the second; AccountDetailView is the
/// first).
///
/// Below the section sits a small explainer footnote — Apple
/// Settings → Display & Brightness pattern (one-line copy that
/// answers "what does System mean?" without a second drill-down).
struct AppearanceDetailView: View {

    @AppStorage(AppTheme.storageKey) private var appThemeRaw: String = AppTheme.system.rawValue

    private var appTheme: AppTheme { AppTheme.resolve(rawValue: appThemeRaw) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                themeSection
                explainerFootnote
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.md)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.appearance.theme.row")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Theme section

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("settings.section.appearance")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)
                .padding(.leading, AppSpacing.md)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(Array(AppTheme.allCases.enumerated()), id: \.element.id) { offset, theme in
                    Button {
                        select(theme)
                    } label: {
                        themeRow(theme)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(theme == appTheme ? [.isButton, .isSelected] : .isButton)

                    if offset < AppTheme.allCases.count - 1 {
                        sectionDivider
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .compositingGroup()
            .appShadow(.soft)
        }
    }

    /// Inset hairline — same recipe as `SettingsTabView.rowDivider` /
    /// `AccountDetailView.sectionDivider`. 12pt cardRow padding +
    /// 24pt icon column + 12pt HStack spacing = 48pt leading inset
    /// so the line aligns with the title text edge.
    private var sectionDivider: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 24 + AppSpacing.md)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func themeRow(_ theme: AppTheme) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: theme.systemImageName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            Text(theme.localizedNameKey)
                .font(.app.body)
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: AppSpacing.sm)

            // Apple "right-side checkmark" radio idiom (Settings →
            // Display & Brightness → Appearance). Reserves the
            // 16pt slot even when not selected so row widths stay
            // identical and don't jump on selection change.
            Image(systemName: "checkmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .opacity(theme == appTheme ? 1 : 0)
                .frame(width: 16, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: - Explainer

    /// Short one-line copy that lives **below** the section card —
    /// Apple Settings.app footer-text pattern. Answers "what does
    /// System mean?" without a second drill-down.
    private var explainerFootnote: some View {
        Text("settings.appearance.theme.detail.description")
            .font(.app.footnote)
            .foregroundStyle(Color.app.textSecondary)
            .padding(.horizontal, AppSpacing.md)
            .padding(.top, AppSpacing.xs)
            .accessibilityHint(Text("settings.appearance.theme.detail.description"))
    }

    // MARK: - Selection

    /// Light haptic on every actual change (Apple Settings.app
    /// commits-on-tap with subtle feedback). Re-tapping the active
    /// row is a no-op — no haptic, no AppStorage write — to match the
    /// system "tap selected row" feel (silent acknowledgement).
    private func select(_ theme: AppTheme) {
        guard appThemeRaw != theme.rawValue else { return }
        appThemeRaw = theme.rawValue
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

#if DEBUG
#Preview("Appearance — light start") {
    NavigationStack {
        AppearanceDetailView()
    }
}
#endif

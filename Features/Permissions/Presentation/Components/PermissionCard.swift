import SwiftUI

/// Renders a single permission pre-prompt:
/// - Large tinted icon hero.
/// - Headline + description.
/// - A list of value bullets (why the user should say yes).
/// - Primary CTA (Allow / Open Settings) and secondary "Not now".
///
/// The view is purely presentational — all state comes from the parent
/// `PermissionsFlowViewModel`.
struct PermissionCard: View {

    let icon: AppIcon
    let tint: Color
    let titleKey: LocalizedStringKey
    let descriptionKey: LocalizedStringKey
    let bullets: [LocalizedStringKey]

    let primaryTitleKey: LocalizedStringKey
    /// `nil` hides the secondary button (2026-12-20: the location step
    /// leads straight to the system prompt, as App Review expects).
    let secondaryTitleKey: LocalizedStringKey?
    let isRequesting: Bool
    let statusMessageKey: LocalizedStringKey?

    let onPrimary: () -> Void
    let onSecondary: () -> Void

    /// C138: optional content between the description and the bullets
    /// (the community card's "how others will see you" preview).
    var accessory: AnyView? = nil
    /// C138: optional small print under the bullets (legal note).
    var footer: AnyView? = nil
    /// Hero circle diameter; the community card uses a smaller one so
    /// its longer content fits with both buttons (2026-12-15).
    var heroSize: CGFloat = 160

    var body: some View {
        VStack(spacing: AppSpacing.xl) {
            hero

            VStack(spacing: AppSpacing.sm) {
                Text(titleKey)
                    .font(.app.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.app.textPrimary)
                    .multilineTextAlignment(.center)

                Text(descriptionKey)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.md)
            }

            if let accessory {
                accessory
            }

            bulletList

            if let footer {
                footer
            }

            if let statusMessageKey {
                Text(statusMessageKey)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.md)
            }

            Spacer(minLength: 0)

            actions
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.vertical, AppSpacing.xl)
    }

    // MARK: - Subviews

    private var hero: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.12))
                .frame(width: heroSize, height: heroSize)
            Image(app: icon)
                .font(.system(size: heroSize * 0.4, weight: .semibold))
                .foregroundStyle(tint)
        }
        .padding(.top, AppSpacing.lg)
    }

    private var bulletList: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            ForEach(Array(bullets.enumerated()), id: \.offset) { _, bullet in
                HStack(alignment: .top, spacing: AppSpacing.sm) {
                    Image(app: .checkmark)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(tint)
                        .frame(width: 20, height: 20)
                        .background(
                            Circle().fill(tint.opacity(0.15))
                        )
                    Text(bullet)
                        .font(.app.subheadline)
                        .foregroundStyle(Color.app.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actions: some View {
        VStack(spacing: AppSpacing.sm) {
            AppButton(
                primaryTitleKey,
                variant: .primary,
                size: .large,
                isLoading: isRequesting
            ) { onPrimary() }

            if let secondaryTitleKey {
                AppButton(
                    secondaryTitleKey,
                    variant: .tertiary,
                    size: .medium
                ) { onSecondary() }
            }
        }
    }
}

#if DEBUG
#Preview {
    PermissionCard(
        icon: .locationOn,
        tint: .orange,
        titleKey: "permissions.location.title",
        descriptionKey: "permissions.location.description",
        bullets: [
            "permissions.location.bullet.tag",
            "permissions.location.bullet.map",
            "permissions.location.bullet.travel"
        ],
        primaryTitleKey: "permissions.action.allow",
        secondaryTitleKey: "permissions.action.notNow",
        isRequesting: false,
        statusMessageKey: nil,
        onPrimary: {},
        onSecondary: {}
    )
    .background(Color.app.background)
}
#endif

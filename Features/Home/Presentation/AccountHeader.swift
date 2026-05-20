import SwiftUI

/// Sticky account header for the Home tab — full-mode only
/// (C72 polish v3.3 — collapse-on-scroll removed after a real-device
/// freeze caused by a feedback loop between the morphing
/// `safeAreaInset(.top)` height and the scroll-offset preference
/// probe in `HomeView`. The compact bar wasn't earning its real
/// estate at the current insight count anyway — short scroll, no
/// payoff for the morph cost).
///
/// The hero IS the header, mounted in `HomeView` via
/// `safeAreaInset(.top)` so scroll content slides UNDER it. There
/// is no nav-bar (`.toolbar(.hidden, for: .navigationBar)` on the
/// parent) — the tab-bar label already announces the section, same
/// as GeoMap.
///
/// Layout:
///
/// ```
/// ┌───────────────────────────────────────────────┐
/// │  ◯◯◯   Andrei K                          ⎋    │
/// │  Avatar 🇷🇺 Russia                            │
/// │   56pt  Member since April 2026               │
/// │                                               │
/// │         ●─●─●─○─○                             │
/// └───────────────────────────────────────────────┘
/// ```
///
/// Interaction
/// -----------
///
/// - **Identity row** (avatar + name + secondary lines) tap →
///   `onIdentityTap()` → `EditProfileSheet` (Apple Music "now
///   playing card is the affordance" pattern). Whole left side is
///   one tap target.
/// - **Achievement strip** badges have their own tap-targets
///   (`onAchievementTap`); they don't bubble to identity tap.
/// - **Sign-out** is a separate Button on the trailing edge.
///
/// Background + bottom edge
/// ------------------------
///
/// Solid `Color.app.background` (no material blur — content showing
/// through was the whole reason we ditched the nav-bar approach in
/// polish v1). A 0.5pt `borderSubtle` hairline always sits at the
/// bottom edge (Apple Settings → grouped-list section separator)
/// so the pinned header is unambiguously delimited from the
/// scrollable content below — especially important since the
/// scroll surface uses `backgroundSecondary` and the colour change
/// alone might be subtle in some appearance modes.
struct AccountHeader: View {

    let profile: UserProfile
    let achievements: [Achievement]

    /// Tap on avatar/name/secondary lines → `EditProfileSheet`.
    let onIdentityTap: () -> Void

    /// Tap on an unlocked achievement badge → `AchievementDetailSheet`.
    let onAchievementTap: @MainActor (Achievement) -> Void

    /// Tap on the sign-out icon. Wired to `AppRouter.signOut()` by
    /// `HomeView`.
    let onSignOut: () -> Void

    // MARK: - Geometry

    /// Avatar diameter. Drives both the avatar `frame` and the
    /// leading indent of the achievement strip (so the strip aligns
    /// under the name, not under the avatar circle).
    private let avatarSize: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            identityRow
            AchievementStripView(
                achievements: achievements,
                onUnlockedTap: onAchievementTap
            )
            .padding(.leading, avatarSize + AppSpacing.md)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.top, AppSpacing.md)
        .padding(.bottom, AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.app.background)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.app.borderSubtle)
                .frame(height: 0.5)
        }
    }

    // MARK: - Identity row

    private var identityRow: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            identityButton
            Spacer(minLength: AppSpacing.sm)
            signOutButton
        }
    }

    /// Avatar + text wrapped in a Button so the whole left side is
    /// one tap target. `.contentShape(Rectangle())` makes the gaps
    /// between avatar and text tappable too (otherwise SwiftUI
    /// only reigsters taps on the opaque pixels of the children).
    private var identityButton: some View {
        Button(action: onIdentityTap) {
            HStack(alignment: .center, spacing: AppSpacing.md) {
                avatarView
                identityText
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: profile.displayName))
        .accessibilityHint("home.identity.tap.hint")
        .accessibilityAddTraits(.isButton)
    }

    private var avatarView: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.12))
            Text(profile.initials.isEmpty ? "☕" : profile.initials)
                .font(.system(size: avatarSize * 0.42, weight: .bold, design: .rounded))
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
        }
        .frame(width: avatarSize, height: avatarSize)
    }

    private var identityText: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(profile.displayName)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            secondaryLines
        }
    }

    @ViewBuilder
    private var secondaryLines: some View {
        if let country = CountryCatalog.find(profile.countryCode) {
            HStack(spacing: AppSpacing.xxs) {
                Text(verbatim: country.flagEmoji)
                    .font(.app.subheadline)
                Text(verbatim: country.displayName)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }

        Text(
            "home.identity.memberSince \(HomeMemberSinceFormatter.format(profile.createdAt))"
        )
        .font(.app.footnote)
        .foregroundStyle(Color.app.textSecondary)
    }

    private var signOutButton: some View {
        Button(action: onSignOut) {
            Image(app: .signOut)
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("home.action.signOut")
        .accessibilityIdentifier("home.signOut")
    }
}

#if DEBUG
private enum AccountHeaderPreviewFixtures {
    static let profile = UserProfile(
        userID: "u1",
        firstName: "Andrei",
        lastName: "Prikhodko",
        countryCode: "RU",
        baseCurrencyCode: "USD",
        avatarURL: nil,
        privacyAcceptedAt: .now,
        createdAt: .now.addingTimeInterval(-86_400 * 90),
        updatedAt: .now
    )
    static let achievements: [Achievement] = [
        .init(id: .traveller,    tier: .epic,   unlockedAt: .now.addingTimeInterval(-86_400 * 1)),
        .init(id: .streakKeeper, tier: .rare,   unlockedAt: .now.addingTimeInterval(-86_400 * 4)),
        .init(id: .newcomer,     tier: .common, unlockedAt: .now.addingTimeInterval(-86_400 * 90)),
    ]
}

#Preview("Account header") {
    AccountHeader(
        profile: AccountHeaderPreviewFixtures.profile,
        achievements: AccountHeaderPreviewFixtures.achievements,
        onIdentityTap: {},
        onAchievementTap: { _ in },
        onSignOut: {}
    )
}

#Preview("Account header — empty achievements") {
    AccountHeader(
        profile: AccountHeaderPreviewFixtures.profile,
        achievements: [],
        onIdentityTap: {},
        onAchievementTap: { _ in },
        onSignOut: {}
    )
}
#endif

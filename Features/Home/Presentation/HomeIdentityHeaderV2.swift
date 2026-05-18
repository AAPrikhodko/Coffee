import SwiftUI

/// Home v2 identity hero (C69 — replaces the v1 `HomeIdentityHeader`
/// stacked-centred layout with a B1 "Apple Music"-style left-aligned
/// row + achievement strip underneath).
///
/// Layout:
///
/// ```
/// ┌───────────────────────────────────────────────┐
/// │  ◯◯◯   Andrei K                               │
/// │  Avatar 🇷🇺 Russia                            │
/// │   72pt  Member since April 2026               │
/// │                                               │
/// │  ●─●─●─○─○   (achievement strip)              │
/// └───────────────────────────────────────────────┘
/// ```
///
/// Interaction
/// -----------
///
/// The whole **identity row** (avatar + name + secondary lines) is
/// a single tap target → `onIdentityTap()` opens `EditProfileSheet`.
/// This replaces the C68 "tap on avatar only" debug entry — Apple
/// Music's "now playing" card teaches the same pattern (whole hero
/// is the affordance, not just one sub-element).
///
/// Achievement badges have their own tap-targets inside the strip
/// (`onAchievementTap`) — those don't bubble up to the identity tap.
///
/// Collapse behaviour
/// ------------------
///
/// C69 polish v1: the scroll-driven shrink/fade logic was removed.
/// The compact form now lives **in the navigation bar** as a
/// crossfade (Apple Music Playlist pattern — see `HomeView.toolbar`
/// + `HomeIdentityCompactBar`), not inside this hero. The hero
/// always renders at full size and scrolls naturally with the
/// scroll content. This keeps `HomeIdentityHeaderV2` reusable for
/// surfaces that don't have a scroll (Settings → Profile section
/// in Phase 7 can drop it in unchanged).
struct HomeIdentityHeaderV2: View {

    let profile: UserProfile
    let achievements: [Achievement]

    /// Tap on avatar/name/secondary lines → identity-sheet entry.
    /// Wired to `EditProfileSheet` by `HomeView`.
    let onIdentityTap: () -> Void

    /// Tap on an unlocked achievement badge → detail sheet. Wired
    /// to `AchievementDetailSheet` by `HomeView`.
    let onAchievementTap: @MainActor (Achievement) -> Void

    /// Avatar size in expanded state. Single source of truth — used
    /// both for the avatar's `frame(width:height:)` and for indenting
    /// the achievement strip so it lines up under the name (not under
    /// the avatar circle, which would feel "lost in space").
    private let avatarSize: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            identityRow
            AchievementStripView(
                achievements: achievements,
                onUnlockedTap: onAchievementTap
            )
            // Strip aligns under the name, not under the avatar, so
            // it visually belongs to "the user" not "a row about the
            // user". Indent = avatar size + the HStack spacing.
            .padding(.leading, avatarSize + AppSpacing.md)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Identity row

    private var identityRow: some View {
        Button(action: onIdentityTap) {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                avatarView
                identityText
                Spacer(minLength: 0)
                chevron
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
                .font(.system(size: avatarSize * 0.42, weight: .bold))
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
        }
        .frame(width: avatarSize, height: avatarSize)
    }

    @ViewBuilder
    private var identityText: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(profile.displayName)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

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
    }

    private var chevron: some View {
        Image(systemName: "chevron.forward")
            .font(.app.footnote.weight(.semibold))
            .foregroundStyle(Color.app.textTertiary)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Identity — populated") {
    let profile = UserProfile(
        userID: "u1",
        firstName: "Andrei",
        lastName: "K",
        countryCode: "RU",
        baseCurrencyCode: "USD",
        avatarURL: nil,
        privacyAcceptedAt: .now,
        createdAt: .now.addingTimeInterval(-86_400 * 90),
        updatedAt: .now
    )
    let achievements: [Achievement] = [
        .init(id: .traveller, tier: .epic, unlockedAt: .now.addingTimeInterval(-86_400 * 1)),
        .init(id: .streakKeeper, tier: .rare, unlockedAt: .now.addingTimeInterval(-86_400 * 4)),
        .init(id: .newcomer, tier: .common, unlockedAt: .now.addingTimeInterval(-86_400 * 90)),
    ]
    return HomeIdentityHeaderV2(
        profile: profile,
        achievements: achievements,
        onIdentityTap: {},
        onAchievementTap: { _ in }
    )
    .padding()
}

#Preview("Identity — empty achievements") {
    let profile = UserProfile(
        userID: "u1",
        firstName: "Andrei",
        lastName: "K",
        countryCode: "RU",
        baseCurrencyCode: "USD",
        avatarURL: nil,
        privacyAcceptedAt: .now,
        createdAt: .now.addingTimeInterval(-86_400 * 90),
        updatedAt: .now
    )
    return HomeIdentityHeaderV2(
        profile: profile,
        achievements: [],
        onIdentityTap: {},
        onAchievementTap: { _ in }
    )
    .padding()
}
#endif

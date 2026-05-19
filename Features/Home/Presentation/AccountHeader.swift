import SwiftUI

/// Sticky two-mode account header for the Home tab (C69 polish v1.2 —
/// supersedes `HomeIdentityHeaderV2` + `HomeIdentityCompactBar` +
/// nav-bar title-swap from polish v1/v1.1).
///
/// Why this exists
/// ---------------
///
/// Polish v1.1 tried to crossfade between a full hero (in scroll
/// content) and a compact bar (in the navigation bar `principal`
/// slot). Two visual issues never fully went away:
///
/// 1. The system nav-bar background is translucent by default, so
///    even with `.toolbarBackground(.visible)` the full hero name
///    showed through the bar during the scroll transition window.
/// 2. The principal-slot crossfade required precise sync between
///    `isCompactShown` toggling and the hero name scrolling out of
///    sight; user manual smoke kept catching the in-between frame.
///
/// The fix is to **own the entire top chrome**:
///
/// - **There is no navigation bar on Home.** `.toolbar(.hidden, for:
///   .navigationBar)` removes it entirely. "Home" title goes away —
///   the tab-bar item label already announces the section (same as
///   how GeoMap works).
/// - **The hero IS the header.** Mounted via `safeAreaInset(.top)`,
///   so scroll content slides UNDER it. There is no second copy in
///   the scroll content. Overlap is impossible by construction.
/// - **Two modes via a single `isCompact: Bool`.** Full = avatar +
///   name + country + member-since + achievement strip + sign-out.
///   Compact = small avatar + name + sign-out. Secondary content
///   fades in/out via `.transition(.opacity.combined(...))`; avatar
///   frame and surrounding padding animate via the implicit
///   `.animation(.easeInOut, value: isCompact)`.
///
/// Mode switching is driven by the parent (`HomeView`) via a
/// bistable-with-hysteresis scroll-offset observer (same pattern
/// from polish v1.1, retuned for the new header geometry).
///
/// Layout (full mode):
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
/// Layout (compact mode):
///
/// ```
/// ┌───────────────────────────────────────────────┐
/// │  ●  Andrei K                              ⎋   │
/// │ 32pt                                          │
/// └───────────────────────────────────────────────┘
/// │ <— hairline divider                           │
/// ```
///
/// Interaction
/// -----------
///
/// - **Identity row** (avatar + name + secondary lines) tap →
///   `onIdentityTap()` → `EditProfileSheet` (Apple Music "now
///   playing card is the affordance" pattern). Whole left side is
///   the tap target in both modes.
/// - **Achievement strip** badges have their own tap-targets
///   (`onAchievementTap`); they don't bubble to identity tap.
/// - **Sign-out** is a separate Button on the right in both modes —
///   never moves, so the user's muscle memory keeps working as the
///   header morphs.
///
/// Background + bottom edge
/// ------------------------
///
/// Solid `Color.app.background` (no material blur — we already
/// learned that material lets content show through). A 0.5pt
/// `borderSubtle` hairline always sits at the bottom edge (Apple
/// Settings → grouped-list section separator pattern) so the pinned
/// header is unambiguously delimited from the scrollable content
/// below — especially important now that the scroll surface uses
/// `backgroundSecondary` and the colour change alone might be
/// subtle in some appearance modes (C72 polish v1.1).
struct AccountHeader: View {

    let profile: UserProfile
    let achievements: [Achievement]

    /// Bistable mode flag. The parent flips it via hysteresis on
    /// scroll offset (see `HomeView.updateCompactState`). Animated
    /// implicitly via the modifier on the body — there is no
    /// internal animation state.
    let isCompact: Bool

    /// Tap on avatar/name/secondary lines → `EditProfileSheet`.
    /// Same closure in both modes (the visible affordance shrinks
    /// but the action is identical).
    let onIdentityTap: () -> Void

    /// Tap on an unlocked achievement badge → `AchievementDetailSheet`.
    /// Strip is only visible in full mode, so this is dead in
    /// compact — but we accept the closure unconditionally to keep
    /// the API symmetric.
    let onAchievementTap: @MainActor (Achievement) -> Void

    /// Tap on the sign-out icon. Wired to `AppRouter.signOut()` by
    /// `HomeView`. Lives on the trailing edge in both modes.
    let onSignOut: () -> Void

    // MARK: - Geometry

    /// Avatar diameter in full vs compact. Single source of truth
    /// used both for the avatar `frame` and for the leading indent
    /// of the achievement strip (so the strip aligns under the
    /// name, not under the avatar circle).
    private var avatarSize: CGFloat { isCompact ? 32 : 56 }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            identityRow
            // Achievement strip only renders in full mode. The
            // transition combines opacity with an upward slide so
            // collapse reads as "sucked up into the bar" — a more
            // natural reverse of the "drop down" idiom.
            if !isCompact {
                AchievementStripView(
                    achievements: achievements,
                    onUnlockedTap: onAchievementTap
                )
                .padding(.leading, avatarSize + AppSpacing.md)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.top, AppSpacing.md)
        .padding(.bottom, isCompact ? AppSpacing.sm : AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.app.background)
        .overlay(alignment: .bottom) {
            // Always-on 0.5pt hairline (Apple Settings → grouped-list
            // section separator). Anchors the pinned chrome above the
            // scrollable content in both full and compact modes —
            // doubly important since C72 polish v1.1, where the scroll
            // surface switched to `backgroundSecondary` and the colour
            // change alone is sometimes subtle.
            Rectangle()
                .fill(Color.app.borderSubtle)
                .frame(height: 0.5)
        }
        // Single curve for the whole morph. Both the frame /
        // padding changes AND the transitions for the conditionally
        // present subviews ride this animation — guarantees they
        // arrive together rather than drift.
        .animation(.easeInOut(duration: 0.25), value: isCompact)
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

    @ViewBuilder
    private var identityText: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(profile.displayName)
                .font(
                    isCompact
                        ? .system(.headline, design: .rounded, weight: .semibold)
                        : .system(.title2, design: .rounded, weight: .bold)
                )
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            // Secondary lines only render in full mode. They fade
            // in/out via the parent .animation block — no per-line
            // .transition needed because the whole subtree appears
            // or disappears together.
            if !isCompact {
                secondaryLines
                    .transition(.opacity)
            }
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

#Preview("Account header — full") {
    AccountHeader(
        profile: AccountHeaderPreviewFixtures.profile,
        achievements: AccountHeaderPreviewFixtures.achievements,
        isCompact: false,
        onIdentityTap: {},
        onAchievementTap: { _ in },
        onSignOut: {}
    )
}

#Preview("Account header — compact") {
    AccountHeader(
        profile: AccountHeaderPreviewFixtures.profile,
        achievements: AccountHeaderPreviewFixtures.achievements,
        isCompact: true,
        onIdentityTap: {},
        onAchievementTap: { _ in },
        onSignOut: {}
    )
}

#Preview("Account header — empty achievements (full)") {
    AccountHeader(
        profile: AccountHeaderPreviewFixtures.profile,
        achievements: [],
        isCompact: false,
        onIdentityTap: {},
        onAchievementTap: { _ in },
        onSignOut: {}
    )
}
#endif

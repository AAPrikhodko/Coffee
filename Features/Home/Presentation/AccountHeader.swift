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
/// │  ◯◯◯   Andrei K                               │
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
///   `onIdentityTap()` → pushed `AccountView` (C92; was a modal
///   `EditProfileSheet` pre-C92). Apple Music "now playing card is
///   the affordance" pattern — whole left side is one tap target.
/// - **Achievement strip** badges have their own tap-targets
///   (`onAchievementTap`); they don't bubble to identity tap.
/// - **Sign-out** moved to Settings → Account → Sign Out in C74
///   (Phase 7 spec: account-management lives in one place, not split
///   between Home header and Settings). The sign-out icon used to
///   sit on the trailing edge here.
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

    /// Per-id progress for every catalog achievement, in render
    /// order (C83). Unlocked + locked render uniformly via
    /// `AchievementStripView`'s circular ring slots.
    let progresses: [AchievementProgress]

    /// Set of `AchievementID.rawValue`s the user has been celebrated
    /// for on this device (sourced from `HomeViewModel.celebratedIDs`).
    /// Forwarded into `AchievementStripView` so the strip renders
    /// sticky-earned slots — see C90.b. Default `[]` keeps preview
    /// fixtures on raw `progress.isUnlocked` rendering.
    let celebratedIDs: Set<String>

    /// Tap on avatar/name/secondary lines → push `AccountView`
    /// (C92; pre-C92 this opened a modal `EditProfileSheet`).
    let onIdentityTap: () -> Void

    /// Tap on any strip slot (unlocked or locked) →
    /// `AchievementDetailSheet`.
    let onAchievementTap: @MainActor (AchievementID) -> Void

    /// Tap on the trailing "View all" chip → push
    /// `AllAchievementsView` (C84).
    let onViewAllAchievementsTap: @MainActor () -> Void

    init(
        profile: UserProfile,
        progresses: [AchievementProgress],
        celebratedIDs: Set<String> = [],
        onIdentityTap: @escaping () -> Void,
        onAchievementTap: @escaping @MainActor (AchievementID) -> Void,
        onViewAllAchievementsTap: @escaping @MainActor () -> Void
    ) {
        self.profile = profile
        self.progresses = progresses
        self.celebratedIDs = celebratedIDs
        self.onIdentityTap = onIdentityTap
        self.onAchievementTap = onAchievementTap
        self.onViewAllAchievementsTap = onViewAllAchievementsTap
    }

    // MARK: - Geometry

    /// Avatar diameter. Drives the avatar `frame`. (C83 polish v1
    /// dropped the strip's leading indent — the strip now bleeds to
    /// the screen edges instead of aligning under the name.)
    private let avatarSize: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            identityRow
            // C83 polish v1: strip bleeds to both screen edges
            // (`.padding(.horizontal, -AppSpacing.lg)`) and owns its
            // own internal leading inset (`AppSpacing.md`, set inside
            // `AchievementStripView`). Net effect: first slot sits
            // visibly left of the avatar, trailing content peeks past
            // the right edge — Apple-style horizontal shelf affordance
            // that screams "scroll me". Replaces the C83 v0 design,
            // where the strip was indented under the user's name and
            // the horizontal-scroll cue was buried.
            AchievementStripView(
                progresses: progresses,
                celebratedIDs: celebratedIDs,
                onTap: onAchievementTap,
                onViewAllTap: onViewAllAchievementsTap
            )
            .padding(.horizontal, -AppSpacing.lg)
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
    static let mixedProgresses: [AchievementProgress] = [
        .init(id: .newcomer, current: 1, target: 1),
        .init(id: .experimenter, current: 3, target: 5),
        .init(id: .morningPerson, current: 8, target: 20),
        .init(id: .drinkLover, current: 12, target: 20),
        .init(id: .streakKeeper, current: 1, target: 10),
        .init(id: .bigSpender, current: 30, target: 60),
        .init(id: .explorer, current: 4, target: 10),
        .init(id: .traveller, current: 1, target: 3),
    ]
    static let allLockedProgresses: [AchievementProgress] = AchievementCatalog
        .orderedIDs
        .map { AchievementProgress(id: $0, current: 0, target: 10) }
}

#Preview("Account header — mixed strip") {
    AccountHeader(
        profile: AccountHeaderPreviewFixtures.profile,
        progresses: AccountHeaderPreviewFixtures.mixedProgresses,
        onIdentityTap: {},
        onAchievementTap: { _ in },
        onViewAllAchievementsTap: {}
    )
}

#Preview("Account header — all locked") {
    AccountHeader(
        profile: AccountHeaderPreviewFixtures.profile,
        progresses: AccountHeaderPreviewFixtures.allLockedProgresses,
        onIdentityTap: {},
        onAchievementTap: { _ in },
        onViewAllAchievementsTap: {}
    )
}
#endif

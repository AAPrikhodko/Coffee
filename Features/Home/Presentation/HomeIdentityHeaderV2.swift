import SwiftUI

/// Home v2 identity hero (C69 — replaces the v1 `HomeIdentityHeader`
/// stacked-centred layout with a B1 "Apple Music"-style left-aligned
/// row + achievement strip underneath).
///
/// Layout (expanded state, `collapseProgress == 0`):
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
/// Layout (collapsed state, `collapseProgress == 1`):
///
/// ```
/// ┌───────────────────────────────────────────────┐
/// │  ●  Andrei K                                  │
/// │ 32pt                                          │
/// └───────────────────────────────────────────────┘
/// ```
///
/// Interpolation
/// -------------
///
/// - Avatar size animates 72pt → 32pt linearly with `collapseProgress`.
/// - Secondary lines (country, member-since) fade out 0 → 1 over
///   `progress = 0 → 0.6` (front-loaded so they're gone well before
///   the header is fully collapsed — avoids a cramped collapsed bar).
/// - Achievement strip fades 0 → 1 over `progress = 0 → 0.8`
///   (slightly slower so it stays partially visible until late).
/// - Name stays full opacity throughout — it's the anchor identity.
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
/// Scroll-driven collapse owner
/// ----------------------------
///
/// This view does **not** measure scroll itself — `HomeView` owns the
/// `ScrollView` and computes `collapseProgress` via a `PreferenceKey`,
/// then passes it down. Keeps the header reusable in other surfaces
/// (e.g. Settings → Profile section in Phase 7 may want a non-scroll
/// version with `progress = 0` always).
struct HomeIdentityHeaderV2: View {

    let profile: UserProfile
    let achievements: [Achievement]

    /// 0 = fully expanded, 1 = fully collapsed. Clamped at the call
    /// site, but we defensively clamp again here so the
    /// interpolations stay monotonic for OOB values.
    var collapseProgress: CGFloat = 0

    /// Tap on avatar/name/secondary lines → identity-sheet entry.
    /// Wired to `EditProfileSheet` by `HomeView`.
    let onIdentityTap: () -> Void

    /// Tap on an unlocked achievement badge → detail sheet. Wired
    /// to `AchievementDetailSheet` by `HomeView`.
    let onAchievementTap: @MainActor (Achievement) -> Void

    var body: some View {
        let progress = max(0, min(1, collapseProgress))
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            identityRow(progress: progress)
            if shouldRenderStrip(progress: progress) {
                AchievementStripView(
                    achievements: achievements,
                    onUnlockedTap: onAchievementTap,
                    collapseProgress: stripFade(progress: progress)
                )
                // Strip aligns under the name, not under the avatar,
                // so it visually belongs to "the user" not "a row
                // about the user". Indent matches avatar size + gap
                // when expanded; when collapsed the strip fades
                // away before this nudge matters.
                .padding(.leading, avatarSize(progress: 0) + AppSpacing.md)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Identity row

    @ViewBuilder
    private func identityRow(progress: CGFloat) -> some View {
        Button(action: onIdentityTap) {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                avatarView(progress: progress)
                identityText(progress: progress)
                Spacer(minLength: 0)
                chevron(progress: progress)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: profile.displayName))
        .accessibilityHint("home.identity.tap.hint")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func avatarView(progress: CGFloat) -> some View {
        let size = avatarSize(progress: progress)
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.12))
            Text(profile.initials.isEmpty ? "☕" : profile.initials)
                // Initials scale down as the avatar shrinks; the
                // ratio (size * 0.42) keeps glyph proportions close
                // to the Apple Settings → Apple ID circle pattern.
                .font(.system(size: max(14, size * 0.42), weight: .bold))
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func identityText(progress: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(profile.displayName)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            // Country + member-since fade out together — they share
            // the same "rich identity context" role and read better
            // as a single bloc on collapse. Front-loaded fade
            // (clamped at 0.6) so they're invisible well before the
            // header reaches its 56pt min — avoids a half-faded
            // line peeking out of the compact bar.
            let secondaryOpacity: CGFloat = max(0, 1 - (progress / 0.6))
            if secondaryOpacity > 0.01 {
                if let country = CountryCatalog.find(profile.countryCode) {
                    HStack(spacing: AppSpacing.xxs) {
                        Text(verbatim: country.flagEmoji)
                            .font(.app.subheadline)
                        Text(verbatim: country.displayName)
                            .font(.app.subheadline)
                            .foregroundStyle(Color.app.textSecondary)
                    }
                    .opacity(secondaryOpacity)
                    .accessibilityElement(children: .combine)
                }

                Text(
                    "home.identity.memberSince \(HomeMemberSinceFormatter.format(profile.createdAt))"
                )
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .opacity(secondaryOpacity)
            }
        }
    }

    @ViewBuilder
    private func chevron(progress: CGFloat) -> some View {
        Image(systemName: "chevron.forward")
            .font(.app.footnote.weight(.semibold))
            .foregroundStyle(Color.app.textTertiary)
            .opacity(Double(max(0, 1 - (progress / 0.6))))
            .accessibilityHidden(true)
    }

    // MARK: - Interpolation helpers

    /// Avatar lerp 72 → 32 pt. Linear because the visual is small
    /// enough that easing curves don't add perceptible polish, and
    /// linearity makes the scroll-feel "stick" to the gesture.
    private func avatarSize(progress: CGFloat) -> CGFloat {
        let expanded: CGFloat = 72
        let collapsed: CGFloat = 32
        return expanded + (collapsed - expanded) * progress
    }

    /// Strip starts fading at `progress = 0` and is fully gone at
    /// `progress = 0.8`. Slower than secondary identity lines so
    /// the user sees the achievements survive longer — they're the
    /// reason the strip exists in the hero, after all.
    private func stripFade(progress: CGFloat) -> CGFloat {
        max(0, min(1, progress / 0.8))
    }

    /// Once the strip would be fully faded out, drop it from the
    /// view tree so it stops contributing height + tap area to the
    /// collapsed bar. The fade alone keeps `allowsHitTesting`
    /// gated, but dropping the view entirely is cleaner for
    /// Accessibility focus traversal.
    private func shouldRenderStrip(progress: CGFloat) -> Bool {
        stripFade(progress: progress) < 1.0
    }
}

#if DEBUG
#Preview("Identity — expanded") {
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
        collapseProgress: 0,
        onIdentityTap: {},
        onAchievementTap: { _ in }
    )
    .padding()
}

#Preview("Identity — mid-collapse") {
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
        collapseProgress: 0.5,
        onIdentityTap: {},
        onAchievementTap: { _ in }
    )
    .padding()
}

#Preview("Identity — collapsed") {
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
        collapseProgress: 1.0,
        onIdentityTap: {},
        onAchievementTap: { _ in }
    )
    .padding()
}
#endif

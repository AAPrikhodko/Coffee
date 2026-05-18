import SwiftUI

/// Compact identity row that lives in the `HomeView` navigation bar's
/// `principal` slot (C69 polish v1 — Apple Music Playlist / Apple
/// Music Album detail pattern).
///
/// Why a separate view
/// -------------------
///
/// `HomeIdentityHeaderV2` is the full hero in scroll content; this is
/// its nav-bar twin that fades in via crossfade as the user scrolls
/// the hero up out of view. Two views (not one with a `style` enum)
/// because the layouts are different enough that branching inside one
/// body would be noisier than two small siblings — and the compact
/// bar will likely diverge further (e.g. add a small notification
/// dot, count badge, or session label in future polish).
///
/// Layout
/// ------
///
/// ```
/// ┌──────────────────────────┐
/// │  ●  Andrei K             │
/// │ 24pt                     │
/// └──────────────────────────┘
/// ```
///
/// Tap target is the whole row (Apple Settings → Apple ID title-row
/// pattern). Wired by `HomeView` to the same `EditProfileSheet` the
/// full hero opens. Width is intrinsic; nav-bar centres it within
/// the principal slot (between leading and trailing toolbar items).
struct HomeIdentityCompactBar: View {

    let profile: UserProfile
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AppSpacing.xs) {
                avatarBadge
                Text(profile.displayName)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: profile.displayName))
        .accessibilityHint("home.identity.tap.hint")
        .accessibilityAddTraits(.isButton)
    }

    private var avatarBadge: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.12))
            Text(profile.initials.isEmpty ? "☕" : profile.initials)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
        }
        .frame(width: 24, height: 24)
    }
}

#if DEBUG
#Preview("Compact bar") {
    let profile = UserProfile(
        userID: "u1",
        firstName: "Andrei",
        lastName: "K",
        countryCode: "RU",
        baseCurrencyCode: "USD",
        avatarURL: nil,
        privacyAcceptedAt: .now,
        createdAt: .now,
        updatedAt: .now
    )
    return HomeIdentityCompactBar(profile: profile, onTap: {})
        .padding()
}
#endif

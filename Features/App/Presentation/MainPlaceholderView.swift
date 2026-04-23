import SwiftUI

/// Temporary "You're in!" screen for Phase 1.
///
/// Once the router hands us `.main(user, profile)` we show a short
/// summary of the account that just came online and a "Sign out" button
/// so the full loop (welcome → auth → profile → permissions → main →
/// sign out → welcome) is exercisable end-to-end.
///
/// The real tabbed experience ships in **Phase 2** when the data layer
/// (Firestore records, places, FX) is rewritten against the new auth /
/// profile model. To avoid losing access to the legacy tabs during the
/// transition, this screen exposes a debug link into them.
struct MainPlaceholderView: View {

    let user: AuthUser
    let profile: UserProfile
    let onSignOut: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                hero
                profileCard
                nextStepsCard
                signOutButton
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.xl)
        }
        .background(Color.app.background.ignoresSafeArea())
    }

    // MARK: - Subviews

    private var hero: some View {
        VStack(spacing: AppSpacing.md) {
            ZStack {
                Circle()
                    .fill(Color.app.brandPrimary.opacity(0.12))
                    .frame(width: 120, height: 120)
                Text(profile.initials.isEmpty ? "☕" : profile.initials)
                    .font(.app.title1)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.app.brandPrimary)
            }
            Text(profile.displayName)
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)

            if let email = user.email {
                Text(email)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .padding(.top, AppSpacing.lg)
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("main.placeholder.profile.title")
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)

            infoRow(
                icon: .flag,
                title: "profile.country.label",
                value: CountryCatalog.find(profile.countryCode)?.displayName ?? profile.countryCode
            )

            AppDivider()

            infoRow(
                icon: .currency,
                title: "profile.currency.label",
                value: CurrencyCatalog.find(profile.baseCurrencyCode)?.displayName ?? profile.baseCurrencyCode
            )
        }
        .padding(AppSpacing.lg)
        .background(AppShape.md.fill(Color.app.surfaceRaised))
        .overlay(AppShape.md.stroke(Color.app.borderSubtle, lineWidth: 1))
    }

    private var nextStepsCard: some View {
        InfoBanner(
            tone: .info,
            title: "main.placeholder.hint.title",
            description: "main.placeholder.hint.description"
        )
    }

    private var signOutButton: some View {
        AppButton(
            "main.placeholder.signOut",
            variant: .destructive,
            size: .large,
            leadingIcon: .signOut
        ) { onSignOut() }
    }

    // MARK: - Helpers

    private func infoRow(icon: AppIcon, title: LocalizedStringKey, value: String) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(app: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                Text(value)
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
            }

            Spacer()
        }
    }
}

#if DEBUG
#Preview {
    MainPlaceholderView(
        user: AuthUser(
            id: "preview",
            email: "andrei@example.com",
            displayName: "Andrei",
            photoURL: nil,
            isAnonymous: false,
            isEmailVerified: true,
            providers: [.email],
            createdAt: .now
        ),
        profile: UserProfile(
            userID: "preview",
            firstName: "Andrei",
            lastName: "K",
            countryCode: "RU",
            baseCurrencyCode: "RUB",
            avatarURL: nil,
            privacyAcceptedAt: .now,
            createdAt: .now,
            updatedAt: .now
        ),
        onSignOut: {}
    )
}
#endif

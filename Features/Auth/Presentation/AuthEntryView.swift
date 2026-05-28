import SwiftUI

/// Provider picker — the first screen a user sees after onboarding.
///
/// Offers Apple, Google, and email sign-up side by side, with a
/// lower-emphasis "Continue as guest" path for friction-averse users, a
/// "Sign in" link for returning users, and a compact legal disclosure.
///
/// The third-party buttons are wired to injected coordinators when provided.
/// When `appleCoordinator` / `googleCoordinator` are `nil` (previews, mock
/// flows), the handlers fall back to a stub credential so the view model
/// still exercises the success path against `AuthServiceMock` without
/// requiring a real provider sheet.
struct AuthEntryView: View {

    @Bindable var viewModel: AuthFlowViewModel
    let appleCoordinator: SignInWithAppleCoordinator?
    let googleCoordinator: SignInWithGoogleCoordinator?
    let navigate: (AuthRoute) -> Void

    init(
        viewModel: AuthFlowViewModel,
        appleCoordinator: SignInWithAppleCoordinator? = nil,
        googleCoordinator: SignInWithGoogleCoordinator? = nil,
        navigate: @escaping (AuthRoute) -> Void
    ) {
        self.viewModel = viewModel
        self.appleCoordinator = appleCoordinator
        self.googleCoordinator = googleCoordinator
        self.navigate = navigate
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                header
                if let error = viewModel.topLevelError {
                    errorBanner(for: error)
                }
                providerStack
                divider
                secondaryActions
                legal
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.top, AppSpacing.xxl)
            .padding(.bottom, AppSpacing.xl)
            .frame(maxWidth: .infinity)
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(app: .tabHome)
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.bottom, AppSpacing.sm)

            Text("auth.entry.title")
                .font(.app.title1)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("auth.entry.subtitle")
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.md)
        }
    }

    private var providerStack: some View {
        VStack(spacing: AppSpacing.md) {
            SocialAuthButton(
                provider: .apple,
                title: "auth.action.signInWithApple",
                isLoading: viewModel.activeProviderSubmission == .apple
            ) {
                handleAppleTapped()
            }
            .accessibilityIdentifier("auth.entry.apple")

            SocialAuthButton(
                provider: .google,
                title: "auth.action.signInWithGoogle",
                isLoading: viewModel.activeProviderSubmission == .google
            ) {
                handleGoogleTapped()
            }
            .accessibilityIdentifier("auth.entry.google")

            AppButton(
                "auth.action.continueWithEmail",
                variant: .secondary,
                size: .large,
                leadingIcon: .email
            ) {
                navigate(.signUp)
            }
            .accessibilityIdentifier("auth.entry.email")
        }
    }

    private var divider: some View {
        // C87 polish (#12): caption under "OR" disambiguates the secondary
        // actions block — the buttons below let the user proceed *without* an
        // account, while the link further down handles returning users.
        VStack(spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.md) {
                dividerLine
                Text("auth.entry.divider")
                    .font(.app.footnote)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.app.textTertiary)
                    .textCase(.uppercase)
                dividerLine
            }
            Text("auth.entry.divider.subtitle")
                .font(.app.caption1)
                .foregroundStyle(Color.app.textTertiary)
                .multilineTextAlignment(.center)
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(height: 1)
    }

    private var secondaryActions: some View {
        VStack(spacing: AppSpacing.md) {
            AppButton.tertiary(
                "auth.action.continueAsGuest",
                size: .medium,
                leadingIcon: .anonymous
            ) {
                Task { await viewModel.continueAsGuest() }
            }
            .accessibilityIdentifier("auth.entry.guest")

            HStack(spacing: AppSpacing.xs) {
                Text("auth.action.alreadyHaveAccount")
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
                Button {
                    navigate(.signIn)
                } label: {
                    Text("auth.action.signIn")
                        .font(.app.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.app.brandPrimary)
                }
                .accessibilityIdentifier("auth.entry.signInLink")
            }
        }
    }

    private var legal: some View {
        Text("auth.entry.legal")
            .font(.app.caption1)
            .foregroundStyle(Color.app.textTertiary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, AppSpacing.md)
            .padding(.top, AppSpacing.sm)
    }

    private func errorBanner(for error: AuthError) -> some View {
        InfoBanner(
            tone: .error,
            title: error.messageKey,
            actionTitle: "common.dismiss",
            action: { viewModel.dismissTopLevelError() }
        )
    }

    // MARK: - Provider actions

    private func handleAppleTapped() {
        let coordinator = appleCoordinator
        Task {
            await viewModel.continueWithApple {
                if let coordinator {
                    return try await coordinator.requestCredential()
                }
                return ExternalCredential.apple(
                    idToken: "mock.apple.idToken",
                    rawNonce: "mock.apple.nonce",
                    fullName: nil
                )
            }
        }
    }

    private func handleGoogleTapped() {
        let coordinator = googleCoordinator
        Task {
            await viewModel.continueWithGoogle {
                if let coordinator {
                    return try await coordinator.requestCredential()
                }
                return ExternalCredential.google(
                    idToken: "mock.google.idToken",
                    accessToken: "mock.google.accessToken"
                )
            }
        }
    }
}

#if DEBUG
#Preview("Entry — default") {
    NavigationStack {
        AuthEntryView(
            viewModel: AuthFlowViewModel(authService: AuthServiceMock()),
            navigate: { _ in }
        )
    }
}
#endif

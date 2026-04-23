import SwiftUI

/// Provider picker — the first screen a user sees after onboarding.
///
/// Offers Apple, Google, and email sign-up side by side, with a
/// lower-emphasis "Continue as guest" path for friction-averse users, a
/// "Sign in" link for returning users, and a compact legal disclosure.
///
/// The third-party buttons are wired to `AuthFlowViewModel` with **mock**
/// credentials for now; C11.5 replaces those handlers with real
/// `ASAuthorizationController` / `GIDSignIn` integration.
struct AuthEntryView: View {

    @Bindable var viewModel: AuthFlowViewModel
    let navigate: (AuthRoute) -> Void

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
        HStack(spacing: AppSpacing.md) {
            dividerLine
            Text("auth.entry.divider")
                .font(.app.footnote)
                .fontWeight(.medium)
                .foregroundStyle(Color.app.textTertiary)
                .textCase(.uppercase)
            dividerLine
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

    // MARK: - Provider action stubs (real impl lands in C11.5)

    private func handleAppleTapped() {
        let mockCredential = ExternalCredential.apple(
            idToken: "mock.apple.idToken",
            rawNonce: "mock.apple.nonce",
            fullName: nil
        )
        Task { await viewModel.continueWithApple(credential: mockCredential) }
    }

    private func handleGoogleTapped() {
        let mockCredential = ExternalCredential.google(
            idToken: "mock.google.idToken",
            accessToken: "mock.google.accessToken"
        )
        Task { await viewModel.continueWithGoogle(credential: mockCredential) }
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

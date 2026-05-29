import SwiftUI

/// Provider picker — the first screen a user sees after onboarding.
///
/// **C87.2 Variant J layout:**
///
///     ┌──────────────────────────────────┐
///     │           Coffee glyph           │
///     │       Welcome to Coffee          │  hero (title + subtitle)
///     │  Sign in or create an account…   │
///     │                                  │
///     │   ✉  Sign in / Sign up           │  primary email-aware CTA
///     │                                  │
///     │  (24 pt gap, no divider)         │
///     │                                  │
///     │   🍎  Continue with Apple         │  OAuth secondary
///     │   G  Continue with Google         │  OAuth secondary
///     │                                  │
///     │      Try without an account      │  guest text-link (tertiary)
///     │      [error banner slot]         │  flex slot — content auto-scrolls
///     ├──────────────────────────────────┤
///     │   Продолжая, ты соглашаешься…    │  pinned via .safeAreaInset(.bottom)
///     └──────────────────────────────────┘
///
/// The split places the dual-purpose email button first so users without an
/// Apple ID / Google account can still see "create new" affordance without
/// hunting for it (C87.2 → addresses Variant J #1 and #2 from the smoke
/// session).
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

    /// Anchor we scroll to whenever a top-level error appears so users on
    /// small phones (SE / mini) don't miss the banner that lands below the
    /// guest link.
    private static let errorAnchor = "auth.entry.errorAnchor"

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
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    header

                    emailCTA
                        .padding(.top, AppSpacing.md)

                    oauthStack

                    guestLink
                        .padding(.top, AppSpacing.sm)

                    errorSlot
                        .id(Self.errorAnchor)

                    Color.clear.frame(height: AppSpacing.md)
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.top, AppSpacing.xxl)
                .padding(.bottom, AppSpacing.xl)
                .frame(maxWidth: .infinity)
            }
            .background(Color.app.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                legal
                    .padding(.horizontal, AppSpacing.xl)
                    .padding(.top, AppSpacing.sm)
                    .padding(.bottom, AppSpacing.md)
                    .frame(maxWidth: .infinity)
                    .background(Color.app.background)
            }
            .onChange(of: viewModel.topLevelError != nil) { _, hasError in
                guard hasError else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(Self.errorAnchor, anchor: .bottom)
                }
            }
        }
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

    /// Primary, brand-filled email-aware CTA. Sits above the OAuth pair so
    /// users without an Apple ID / Google account see "create or sign in"
    /// affordance immediately. The slash separator in the localized title
    /// reads naturally for sighted users; VoiceOver gets a spelled-out
    /// `auth.action.continueWithEmail.a11y` label to avoid pronouncing the
    /// slash literally.
    private var emailCTA: some View {
        AppButton.primary(
            "auth.action.continueWithEmail",
            size: .large,
            leadingIcon: .email
        ) {
            navigate(.emailLookup)
        }
        .accessibilityLabel("auth.action.continueWithEmail.a11y")
        .accessibilityIdentifier("auth.entry.email")
    }

    /// Apple + Google grouped together with a small gap between them, but
    /// no `OR` divider or caption between the email button and this stack —
    /// per Variant J the visual rhythm itself signals grouping.
    private var oauthStack: some View {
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
        }
    }

    /// Tertiary text-link rendered without a button capsule. The lowest
    /// possible visual weight — the user's primary path is up the screen
    /// (provider buttons), this is a soft "just exploring" exit ramp.
    private var guestLink: some View {
        Button {
            Task { await viewModel.continueAsGuest() }
        } label: {
            HStack(spacing: AppSpacing.xs) {
                if viewModel.activeProviderSubmission == .anonymous {
                    ProgressView()
                        .controlSize(.small)
                }
                Text("auth.action.continueAsGuest")
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .buttonStyle(.plain)
        .disabled(viewModel.activeProviderSubmission != nil)
        .accessibilityIdentifier("auth.entry.guest")
    }

    /// Reserved error slot. Always rendered so `ScrollViewReader.scrollTo`
    /// has a stable target, but stays empty (zero-height) when there is no
    /// error to surface.
    @ViewBuilder
    private var errorSlot: some View {
        if let error = viewModel.topLevelError {
            errorBanner(for: error)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.97)),
                    removal: .opacity
                ))
                .animation(.easeOut(duration: 0.2), value: viewModel.topLevelError)
        } else {
            Color.clear.frame(height: 0)
        }
    }

    private var legal: some View {
        Text("auth.entry.legal")
            .font(.app.caption1)
            .foregroundStyle(Color.app.textTertiary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, AppSpacing.md)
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

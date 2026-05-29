import SwiftUI

/// Provider picker — the first screen a user sees after onboarding.
///
/// **C87.3 Variant J final layout:**
///
///     ┌──────────────────────────────────┐
///     │           Coffee glyph           │
///     │       Welcome to Coffee          │  hero (title + subtitle)
///     │  Sign in or create an account…   │
///     │                                  │
///     │   ✉  Войти / Создать  ………………… │  primary email-aware CTA
///     │                                  │
///     │  (40 pt gap)                     │
///     │                                  │
///     │   🍎  Continue with Apple ……… │  OAuth (Apple HIG)
///     │   G   Continue with Google …… │  OAuth (Google brand)
///     │                                  │
///     │   ───────  ИЛИ  ───────          │  divider before guest
///     │                                  │
///     │      Try without an account      │  guest text-link
///     │      [error banner slot]         │  flex slot
///     ├──────────────────────────────────┤
///     │   Продолжая, ты соглашаешься…    │  pinned safeAreaInset bottom
///     └──────────────────────────────────┘
///
/// All three provider buttons are rendered through the new
/// `AuthProviderButton` so their leading 28pt icon slots line up on the
/// exact same X-coordinate, regardless of how long each localised label is.
/// Per-provider colours are kept verbatim — Apple HIG (Sign in with Apple)
/// and Google brand guidelines mandate specific palettes; unifying them
/// would risk App Review rejection. C87.3 polish.
///
/// Third-party buttons are wired to injected coordinators when provided.
/// When `appleCoordinator` / `googleCoordinator` are `nil` (previews, mock
/// flows), the handlers fall back to a stub credential so the view model
/// still exercises the success path against `AuthServiceMock` without
/// requiring a real provider sheet.
struct AuthEntryView: View {

    @Bindable var viewModel: AuthFlowViewModel
    let appleCoordinator: SignInWithAppleCoordinator?
    let googleCoordinator: SignInWithGoogleCoordinator?
    let navigate: (AuthRoute) -> Void

    @Environment(\.colorScheme) private var colorScheme

    /// Tracks whether this view has appeared at least once. On the
    /// **second** appearance (i.e. user popped back from sign-in /
    /// sign-up / reset) we wipe the form so the picker never shows
    /// stale credentials or errors. C87.6 fix #4.
    @State private var didAppearOnce: Bool = false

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

                    // Email CTA gets explicit top padding to "free" it from
                    // the hero block and an extra bottom padding to grow the
                    // gap between it and the OAuth pair below — that gap was
                    // a smoke complaint (24pt felt cramped). Total now 24+16 = 40pt.
                    emailCTA
                        .padding(.top, AppSpacing.md)
                        .padding(.bottom, AppSpacing.md)

                    oauthStack

                    orDivider
                        .padding(.top, AppSpacing.sm)

                    signUpCTA

                    guestLink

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
            .onAppear {
                // C87.6: every appearance dismisses lingering errors
                // from a downstream screen (sign-in / sign-up / reset).
                // The form-clear is gated on a second appearance so
                // the user's first arrival from onboarding doesn't
                // wipe pre-filled state from a deep-link.
                if didAppearOnce {
                    viewModel.clearAuthFormState()
                } else {
                    viewModel.dismissTopLevelError()
                    didAppearOnce = true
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

    private var emailCTA: some View {
        AuthProviderButton(
            titleKey: "auth.action.signInWithEmail",
            accessibilityLabelKey: "auth.action.signInWithEmail.a11y",
            foreground: Color.app.textOnBrand,
            background: Color.app.brandPrimary,
            action: { navigate(.signIn) }
        ) {
            Image(app: .email)
                .font(.system(size: 22, weight: .semibold))
        }
        .accessibilityIdentifier("auth.entry.signIn")
    }

    /// Secondary email CTA that lives below the OR divider, between the
    /// OAuth stack and the guest link. Mirrors the leading-icon shape of
    /// `emailCTA` but uses the surfaceRaised + brandPrimary outline
    /// palette so it doesn't compete with the primary brand-filled
    /// sign-in button visually. C87.5 — replaces the broken
    /// email-aware lookup (Firebase EEP made `emailExists` always
    /// return false; surfacing two explicit entry points is honest +
    /// EEP-immune).
    private var signUpCTA: some View {
        AuthProviderButton(
            titleKey: "auth.action.signUpWithEmail",
            accessibilityLabelKey: "auth.action.signUpWithEmail.a11y",
            foreground: Color.app.brandPrimary,
            background: Color.app.surfaceRaised,
            borderColor: Color.app.brandPrimary,
            borderWidth: 1,
            action: { navigate(.signUp) }
        ) {
            Image(app: .email)
                .font(.system(size: 22, weight: .semibold))
        }
        .accessibilityIdentifier("auth.entry.signUp")
    }

    private var oauthStack: some View {
        VStack(spacing: AppSpacing.md) {
            AuthProviderButton(
                titleKey: "auth.action.signInWithApple",
                isLoading: viewModel.activeProviderSubmission == .apple,
                foreground: appleForeground,
                background: appleBackground,
                action: { handleAppleTapped() }
            ) {
                Image(app: .apple)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            }
            .accessibilityIdentifier("auth.entry.apple")

            AuthProviderButton(
                titleKey: "auth.action.signInWithGoogle",
                isLoading: viewModel.activeProviderSubmission == .google,
                foreground: Color.app.textPrimary,
                background: Color.app.surfaceRaised,
                borderColor: Color.app.borderStrong,
                borderWidth: 1,
                action: { handleGoogleTapped() }
            ) {
                Text(verbatim: "G")
                    .font(.system(size: 22, weight: .bold, design: .default))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(red: 0.26, green: 0.52, blue: 0.96),
                                     Color(red: 0.92, green: 0.26, blue: 0.21),
                                     Color(red: 0.98, green: 0.74, blue: 0.02),
                                     Color(red: 0.20, green: 0.66, blue: 0.33)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .accessibilityIdentifier("auth.entry.google")
        }
    }

    private var orDivider: some View {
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
        // C87.4: legal disclaimer now renders Terms / Privacy as inline
        // markdown links (App Store Review compliance — implicit consent
        // requires reachable policy documents at the moment of tap). URLs
        // come from `AppLinks` via the shared `LegalCopy` helper so this
        // surface stays a one-edit-one-file change when Phase 10 swaps
        // placeholders for real hosted URLs. `.tint(brandPrimary)`
        // recolours the link runs without the need for AttributedString
        // foreground attributes.
        Text(LegalCopy.attributedString(forKey: "auth.entry.legal"))
            .font(.app.caption1)
            .foregroundStyle(Color.app.textTertiary)
            .tint(Color.app.brandPrimary)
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

    // MARK: - Apple HIG palette (kept identical to legacy SocialAuthButton)

    private var appleForeground: Color {
        colorScheme == .dark ? .black : .white
    }

    private var appleBackground: Color {
        colorScheme == .dark ? .white : .black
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

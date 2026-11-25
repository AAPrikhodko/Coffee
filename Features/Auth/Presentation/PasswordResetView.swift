import SwiftUI

/// Dedicated password-reset screen (C87.6).
///
/// **Why a screen and not an inline action / bottom sheet:**
/// - The earlier inline "Forgot password?" tap shared `isSubmitting`
///   with the sign-in submit button, so the wrong button lit up while
///   the request was in flight (smoke-tested complaint).
/// - Success had no visible feedback at all — silent return → user
///   thinks nothing happened.
/// - A dedicated screen makes both the in-flight state and the success
///   confirmation unambiguous, can pre-fill the user's typed email,
///   and matches what Notion / Stripe / Linear do.
///
/// State machine lives on `AuthFlowViewModel.passwordResetState`. The
/// view branches on it: `idle`/`sending` render the email form (button
/// shows a `ProgressView` while sending), `sent` swaps in a success
/// card with a Done CTA that pops back to the entry picker.
struct PasswordResetView: View {

    @Bindable var viewModel: AuthFlowViewModel
    @FocusState private var emailFocused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                header

                switch viewModel.passwordResetState {
                case .idle, .sending:
                    emailField
                    if let error = viewModel.topLevelError {
                        InfoBanner(
                            tone: .error,
                            title: error.messageKey,
                            actionTitle: "common.dismiss",
                            action: { viewModel.dismissTopLevelError() }
                        )
                    }
                case .sent(let email):
                    successCard(email: email)
                }
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.top, AppSpacing.xxl)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            primaryAction
                .padding(.horizontal, AppSpacing.xl)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.md)
                .frame(maxWidth: .infinity)
                .background(Color.app.background)
        }
        .onAppear {
            // Clear any stale top-level error left over from a prior
            // sign-in attempt; the reset screen owns its own error
            // surface and shouldn't inherit signin's red banner.
            viewModel.dismissTopLevelError()
            // Auto-focus the email field unless we landed on the success
            // state (re-entered via back). Tiny delay matches the pattern
            // used by EmailSignInView / EmailSignUpView.
            if viewModel.passwordResetState == .idle {
                Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    emailFocused = true
                }
            }
        }
        .onDisappear {
            // Reset the state machine so popping back and re-pushing
            // Reset starts on the empty form rather than re-showing a
            // stale "Sent to old@example.com" success card.
            viewModel.resetPasswordResetState()
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: AppSpacing.sm) {
            Text("auth.passwordReset.title")
                .font(.app.title1)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("auth.passwordReset.subtitle")
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private var emailField: some View {
        AppTextField(
            label: "auth.field.email",
            placeholder: "auth.field.email.placeholder",
            text: $viewModel.email,
            kind: .email,
            error: viewModel.emailError?.messageKey,
            leadingIcon: .email,
            submitLabel: .go,
            onSubmit: {
                emailFocused = false
                Task { await viewModel.sendPasswordReset() }
            }
        )
        .focused($emailFocused)
        .disabled(viewModel.passwordResetState == .sending)
        .accessibilityIdentifier("auth.passwordReset.email")
    }

    private func successCard(email: String) -> some View {
        VStack(spacing: AppSpacing.md) {
            ZStack {
                Circle()
                    .fill(Color.app.success.opacity(0.15))
                    .frame(width: 96, height: 96)
                Image(app: .checkmark)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Color.app.success)
            }
            .padding(.bottom, AppSpacing.sm)

            Text("auth.passwordReset.sent.title")
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text(verbatim: email)
                .font(.app.body)
                .fontWeight(.medium)
                .foregroundStyle(Color.app.brandPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            Text("auth.passwordReset.sent.subtitle")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.top, AppSpacing.lg)
        .accessibilityIdentifier("auth.passwordReset.success")
    }

    @ViewBuilder
    private var primaryAction: some View {
        switch viewModel.passwordResetState {
        case .idle, .sending:
            AppButton.primary(
                "auth.action.passwordReset.send",
                size: .large,
                isLoading: viewModel.passwordResetState == .sending
            ) {
                emailFocused = false
                Task { await viewModel.sendPasswordReset() }
            }
            .disabled(!canSubmit)
            .accessibilityIdentifier("auth.passwordReset.submit")
        case .sent:
            AppButton.primary(
                "auth.action.done",
                size: .large
            ) {
                dismiss()
            }
            .accessibilityIdentifier("auth.passwordReset.done")
        }
    }

    private var canSubmit: Bool {
        viewModel.passwordResetState != .sending
            && EmailValidator.validate(viewModel.email).isValid
    }
}

#if DEBUG
#Preview("Reset — empty") {
    NavigationStack {
        PasswordResetView(
            viewModel: AuthFlowViewModel(authService: AuthServiceMock())
        )
    }
}
#endif

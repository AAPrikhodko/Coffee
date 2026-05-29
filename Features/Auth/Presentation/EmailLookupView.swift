import SwiftUI

/// Apple-style email-aware intermediate step.
///
/// The user lands here after tapping "Continue with email" on the auth-entry
/// picker. We collect the address, ask Firebase whether it's already
/// registered, and then push either `EmailSignInView` (existing account) or
/// `EmailSignUpView` (new account). Routing is delegated to the parent flow
/// via `onResolved` so this view stays a leaf — it never owns the navigation
/// stack itself.
///
/// See `AuthFlowViewModel.lookupEmail()` for the backend probe and the
/// EEP-mitigation strategy.
struct EmailLookupView: View {

    @Bindable var viewModel: AuthFlowViewModel
    @FocusState private var emailFocused: Bool
    let onResolved: (AuthRoute) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                header

                if let error = viewModel.topLevelError {
                    InfoBanner(
                        tone: .error,
                        title: error.messageKey,
                        actionTitle: "common.dismiss",
                        action: { viewModel.dismissTopLevelError() }
                    )
                }

                emailField
                continueButton
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.top, AppSpacing.xxl)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { emailFocused = true }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(app: .email)
                .font(.system(size: 40))
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.bottom, AppSpacing.sm)

            Text("auth.emailLookup.title")
                .font(.app.title1)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("auth.emailLookup.subtitle")
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.md)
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
            submitLabel: .continue,
            onSubmit: { Task { await resolve() } }
        )
        .focused($emailFocused)
        .accessibilityIdentifier("auth.emailLookup.email")
    }

    private var continueButton: some View {
        AppButton.primary(
            "auth.action.continue",
            size: .large,
            isLoading: viewModel.isLookingUpEmail
        ) {
            emailFocused = false
            Task { await resolve() }
        }
        .disabled(!canSubmit)
        .accessibilityIdentifier("auth.emailLookup.continue")
    }

    // MARK: - Logic

    private var canSubmit: Bool {
        !viewModel.isLookingUpEmail
            && EmailValidator.validate(viewModel.email).isValid
    }

    private func resolve() async {
        guard let route = await viewModel.lookupEmail() else { return }
        onResolved(route)
    }
}

#if DEBUG
#Preview("Email lookup — empty") {
    NavigationStack {
        EmailLookupView(
            viewModel: AuthFlowViewModel(authService: AuthServiceMock()),
            onResolved: { _ in }
        )
    }
}
#endif

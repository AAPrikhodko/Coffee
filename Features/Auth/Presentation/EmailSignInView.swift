import SwiftUI

/// Email + password sign-in form.
///
/// The view is a thin binding layer over `AuthFlowViewModel` — it switches
/// the VM into `.signIn` mode on appear and surfaces validation errors,
/// the top-level auth error banner, and a password reset shortcut.
struct EmailSignInView: View {

    @Bindable var viewModel: AuthFlowViewModel
    @FocusState private var focusedField: Field?
    private let navigate: (AuthRoute) -> Void

    init(
        viewModel: AuthFlowViewModel,
        navigate: @escaping (AuthRoute) -> Void = { _ in }
    ) {
        self.viewModel = viewModel
        self.navigate = navigate
    }

    private enum Field: Hashable {
        case email, password
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                header
                // C111: nothing in the form stays editable while the
                // request is in flight.
                formFields
                    .disabled(viewModel.isSubmitting)
                // C87.6: error banner sits BELOW the form + forgot-password
                // link so the fields never jump when a banner appears /
                // disappears. (Earlier the banner lived above formFields
                // and pushed everything down on each error toggle.)
                forgotPassword
                    .disabled(viewModel.isSubmitting)
                if let error = viewModel.topLevelError {
                    InfoBanner(
                        tone: .error,
                        title: error.messageKey,
                        actionTitle: "common.dismiss",
                        action: { viewModel.dismissTopLevelError() }
                    )
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.top, AppSpacing.xxl)
            .padding(.bottom, AppSpacing.xl)
            .animation(.easeOut(duration: 0.18), value: viewModel.topLevelError)
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        // C87.5: pinned CTA mirrors the AuthEntryView legal-text pattern —
        // submit button always reachable at the thumb's natural rest
        // position, auto-floats above the keyboard. Background match keeps
        // the inset visually invisible when no keyboard is present.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            submitButton
                .padding(.horizontal, AppSpacing.xl)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.md)
                .frame(maxWidth: .infinity)
                .background(Color.app.background)
        }
        .onAppear {
            viewModel.mode = .signIn
            // C87.6: every screen entry starts with a clean error state.
            // Without this, popping back from a failed attempt and
            // re-pushing this view would re-render the stale red banner.
            viewModel.dismissTopLevelError()
            // Tiny delay lets the push animation settle before the
            // keyboard slides in — without it iOS occasionally drops the
            // first focus event on a freshly pushed view.
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                focusedField = .email
            }
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: AppSpacing.sm) {
            Text("auth.signIn.title")
                .font(.app.title1)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("auth.signIn.subtitle")
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private var formFields: some View {
        VStack(spacing: AppSpacing.md) {
            AppTextField(
                label: "auth.field.email",
                placeholder: "auth.field.email.placeholder",
                text: $viewModel.email,
                kind: .email,
                error: viewModel.emailError?.messageKey,
                leadingIcon: .email,
                submitLabel: .next,
                onSubmit: { focusedField = .password }
            )
            .focused($focusedField, equals: .email)
            .accessibilityIdentifier("auth.signIn.email")

            AppTextField(
                label: "auth.field.password",
                placeholder: "auth.field.password.placeholder",
                text: $viewModel.password,
                kind: .password,
                error: viewModel.passwordError?.messageKey,
                leadingIcon: .password,
                submitLabel: .go,
                onSubmit: {
                    focusedField = nil
                    Task { await viewModel.submit() }
                }
            )
            .focused($focusedField, equals: .password)
            .accessibilityIdentifier("auth.signIn.password")
        }
    }

    /// "Forgot password?" pushes a dedicated screen (`PasswordResetView`).
    /// C87.6 redesign: the prior inline action shared `isSubmitting`
    /// with the sign-in submit button (loading state lit on the wrong
    /// button) and gave no feedback on success. The push variant gets
    /// its own state machine + success card.
    private var forgotPassword: some View {
        HStack {
            Spacer()
            Button {
                navigate(.passwordReset)
            } label: {
                Text("auth.action.forgotPassword")
                    .font(.app.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.app.brandPrimary)
            }
            .accessibilityIdentifier("auth.signIn.forgotPassword")
        }
    }

    private var submitButton: some View {
        AppButton.primary(
            "auth.action.signIn",
            size: .large,
            isLoading: viewModel.isSubmitting
        ) {
            focusedField = nil
            Task { await viewModel.submit() }
        }
        .disabled(!viewModel.canSubmit)
        .accessibilityIdentifier("auth.signIn.submit")
    }
}

#if DEBUG
#Preview("Sign in — empty") {
    NavigationStack {
        EmailSignInView(viewModel: AuthFlowViewModel(authService: AuthServiceMock()))
    }
}
#endif

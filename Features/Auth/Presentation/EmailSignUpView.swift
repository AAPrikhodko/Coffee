import SwiftUI

/// Email sign-up form with an inline password-strength meter.
///
/// Field-level validation is debounced by `AuthFlowViewModel` — the VM
/// clears individual errors as the user edits, and re-validates on submit.
struct EmailSignUpView: View {

    @Bindable var viewModel: AuthFlowViewModel
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case email, password, confirmation
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                header
                // C111: nothing in the form stays editable while the
                // request is in flight.
                formFields
                    .disabled(viewModel.isSubmitting)
                // C87.6: error banner moved BELOW the fields so it
                // never reflows the form layout when toggled. Same
                // rationale as the EmailSignInView fix.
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
        // C87.5: pinned CTA — see EmailSignInView for the rationale.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            submitButton
                .padding(.horizontal, AppSpacing.xl)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.md)
                .frame(maxWidth: .infinity)
                .background(Color.app.background)
        }
        .onAppear {
            viewModel.mode = .signUp
            // C87.6: clear stale top-level error from a prior sign-up
            // attempt (e.g. "email already registered") so re-entering
            // the screen always starts clean.
            viewModel.dismissTopLevelError()
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                focusedField = .email
            }
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: AppSpacing.sm) {
            Text("auth.signUp.title")
                .font(.app.title1)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("auth.signUp.subtitle")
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
            .accessibilityIdentifier("auth.signUp.email")

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                AppTextField(
                    label: "auth.field.password",
                    placeholder: "auth.field.password.placeholder",
                    text: $viewModel.password,
                    kind: .newPassword,
                    helper: "auth.field.password.helper",
                    error: viewModel.passwordError?.messageKey,
                    leadingIcon: .password,
                    submitLabel: .next,
                    onSubmit: { focusedField = .confirmation }
                )
                .focused($focusedField, equals: .password)
                .accessibilityIdentifier("auth.signUp.password")

                PasswordStrengthMeter(
                    strength: viewModel.passwordStrength,
                    isVisible: !viewModel.password.isEmpty
                )
                .padding(.horizontal, AppSpacing.xs)

                if viewModel.shouldShowWeakPasswordWarning {
                    Label {
                        Text("auth.field.password.warning.weak")
                            .font(.app.footnote)
                    } icon: {
                        Image(app: .warning)
                            .imageScale(.small)
                    }
                    .foregroundStyle(Color.app.warning)
                    .padding(.horizontal, AppSpacing.xs)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: viewModel.shouldShowWeakPasswordWarning)

            AppTextField(
                label: "auth.field.passwordConfirmation",
                placeholder: "auth.field.passwordConfirmation.placeholder",
                text: $viewModel.passwordConfirmation,
                kind: .newPassword,
                error: viewModel.confirmationError?.messageKey,
                leadingIcon: .password,
                submitLabel: .go,
                onSubmit: {
                    focusedField = nil
                    Task { await viewModel.submit() }
                }
            )
            .focused($focusedField, equals: .confirmation)
            .accessibilityIdentifier("auth.signUp.confirmation")
        }
    }

    private var submitButton: some View {
        AppButton.primary(
            "auth.action.signUp",
            size: .large,
            isLoading: viewModel.isSubmitting
        ) {
            focusedField = nil
            Task { await viewModel.submit() }
        }
        .disabled(!viewModel.canSubmit)
        .accessibilityIdentifier("auth.signUp.submit")
    }
}

#if DEBUG
#Preview("Sign up — empty") {
    NavigationStack {
        EmailSignUpView(viewModel: AuthFlowViewModel(authService: AuthServiceMock()))
    }
}
#endif

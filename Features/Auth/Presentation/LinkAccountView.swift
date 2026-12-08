import SwiftUI

/// Email + password form that turns a guest session into a real account.
///
/// Visually this is `EmailSignUpView` — same field stack, same strength
/// meter, same pinned CTA — because it *is* the same task from the user's
/// side and inventing a second look for it would only make the app feel
/// less coherent. What differs is the framing: the header says what is at
/// stake (the records already saved), and the submit button links rather
/// than creating a second account.
///
/// Pushed from `AccountView`'s guest section rather than presented modally,
/// so the back swipe leaves the user exactly where they were instead of
/// dropping them out of a sheet mid-decision.
struct LinkAccountView: View {

    @Bindable var viewModel: LinkAccountViewModel

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case email, password, confirmation
    }

    var body: some View {
        analyticsTrackedBody
            .analyticsScreen(.linkAccount)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                header
                // C111: nothing in the form stays editable while the
                // request is in flight.
                formFields
                    .disabled(viewModel.isSubmitting)
                if let messageKey = viewModel.failureMessageKey {
                    InfoBanner(
                        tone: .error,
                        title: messageKey,
                        actionTitle: "common.dismiss",
                        action: { viewModel.dismissFailure() }
                    )
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.top, AppSpacing.xl)
            .padding(.bottom, AppSpacing.xl)
            .animation(.easeOut(duration: 0.18), value: viewModel.failure)
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationTitle("account.link.title")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            submitButton
                .padding(.horizontal, AppSpacing.xl)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.md)
                .frame(maxWidth: .infinity)
                .background(Color.app.background)
        }
        .onAppear {
            viewModel.dismissFailure()
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                focusedField = .email
            }
        }
        // The account screen re-renders from the refreshed auth stream on
        // its own; this view just gets out of the way once the link lands.
        .onChange(of: viewModel.didLink) { _, linked in
            if linked { dismiss() }
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(app: .email)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.bottom, AppSpacing.xxs)
                .accessibilityHidden(true)

            Text("account.link.email.title")
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("account.link.email.subtitle")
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
            .accessibilityIdentifier("account.link.email")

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
                .accessibilityIdentifier("account.link.password")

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
                    Task { await viewModel.linkWithEmail() }
                }
            )
            .focused($focusedField, equals: .confirmation)
            .accessibilityIdentifier("account.link.confirmation")
        }
    }

    private var submitButton: some View {
        AppButton.primary(
            "account.link.email.cta",
            size: .large,
            isLoading: viewModel.isSubmitting
        ) {
            focusedField = nil
            Task { await viewModel.linkWithEmail() }
        }
        .disabled(!viewModel.canSubmit)
        .accessibilityIdentifier("account.link.submit")
    }
}

#if DEBUG
#Preview("Link account — empty") {
    NavigationStack {
        LinkAccountView(
            viewModel: LinkAccountViewModel(
                services: GuestUpgradeServices(
                    authService: AuthServiceMock(initialUser: .previewAnonymous),
                    obtainAppleCredential: {
                        .apple(idToken: "preview", rawNonce: "nonce", fullName: nil)
                    },
                    obtainGoogleCredential: {
                        .google(idToken: "preview", accessToken: nil)
                    }
                )
            )
        )
    }
}
#endif

import SwiftUI

/// 3-step extended-registration wizard.
///
/// Top chrome: progress indicator + back button.
/// Body: a `TabView(.page)` paged by `viewModel.currentStep`.
/// Bottom chrome: primary CTA ("Continue" / "Complete") driven by the VM.
///
/// Swipe-to-page is intentionally disabled — we want the VM's validation
/// rules (`canAdvance`) to gate navigation, which conflicts with free swipe.
public struct ProfileSetupView: View {

    @Bindable var viewModel: ProfileSetupViewModel

    public init(viewModel: ProfileSetupViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            topBar

            TabView(selection: currentStepBinding) {
                ProfileStepAvatarName(viewModel: viewModel)
                    .tag(ProfileSetupViewModel.Step.avatarName)

                ProfileStepCountryCurrency(viewModel: viewModel)
                    .tag(ProfileSetupViewModel.Step.countryCurrency)

                ProfileStepConsent(viewModel: viewModel)
                    .tag(ProfileSetupViewModel.Step.consent)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .indexViewStyle(.page(backgroundDisplayMode: .never))
            .gesture(DragGesture())
            // Eats horizontal swipes so paging happens only via the CTA.
            .disabled(viewModel.isSubmitting)

            bottomBar
        }
        .background(Color.app.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Chrome

    private var topBar: some View {
        // C88 polish (#10): on the first step the back button has no semantic
        // target — there's nowhere to go back to inside the wizard, and
        // tapping it from the auth flow would short-circuit the user back
        // into AuthEntryView mid-onboarding. Replace the disabled-greyed
        // affordance with a transparent placeholder that reserves the same
        // 44pt width so the progress dots stay perfectly centred.
        HStack(alignment: .center, spacing: AppSpacing.md) {
            if viewModel.isOnFirstStep {
                Color.clear.frame(width: 44, height: 44)
            } else {
                Button {
                    viewModel.goBack()
                } label: {
                    Image(app: .back)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.app.textPrimary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isSubmitting)
                .accessibilityLabel("profile.action.back")
            }

            progressDots

            Spacer()
                .frame(width: 44)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, AppSpacing.sm)
    }

    private var progressDots: some View {
        HStack(spacing: AppSpacing.xs) {
            ForEach(ProfileSetupViewModel.Step.allCases, id: \.rawValue) { step in
                Capsule()
                    .fill(step.rawValue <= viewModel.currentStep.rawValue ? Color.app.brandPrimary : Color.app.borderSubtle)
                    .frame(width: step == viewModel.currentStep ? 24 : 8, height: 8)
                    .animation(.easeOut(duration: 0.2), value: viewModel.currentStep)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var bottomBar: some View {
        VStack(spacing: AppSpacing.sm) {
            AppButton(
                viewModel.primaryActionTitle,
                variant: .primary,
                size: .large,
                isLoading: viewModel.isSubmitting
            ) {
                Task { await viewModel.goNext() }
            }
            .disabled(!viewModel.canAdvance)
            .accessibilityIdentifier("profile.primary")
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.top, AppSpacing.md)
        .padding(.bottom, AppSpacing.md)
    }

    // MARK: - Bindings

    private var currentStepBinding: Binding<ProfileSetupViewModel.Step> {
        Binding(
            get: { viewModel.currentStep },
            set: { _ in /* paging is VM-driven */ }
        )
    }
}

#if DEBUG
#Preview("Setup — fresh") {
    ProfileSetupView(
        viewModel: ProfileSetupViewModel(
            userID: "preview",
            profileService: UserProfileServiceMock()
        )
    )
}

#Preview("Setup — pre-filled") {
    ProfileSetupView(
        viewModel: ProfileSetupViewModel(
            userID: "preview",
            profileService: UserProfileServiceMock(),
            initialDraft: UserProfileDraft(
                firstName: "Andrei",
                lastName: "K",
                countryCode: "RU",
                currencyCode: "RUB",
                hasAcceptedPrivacy: false
            )
        )
    )
}
#endif

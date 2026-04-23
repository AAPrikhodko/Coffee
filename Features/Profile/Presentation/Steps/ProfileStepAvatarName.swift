import SwiftUI

/// Step 1 — avatar picker + first/last name inputs.
struct ProfileStepAvatarName: View {

    @Bindable var viewModel: ProfileSetupViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                heading

                AvatarPicker(
                    imageData: avatarBinding,
                    initials: initialsPreview
                )

                VStack(spacing: AppSpacing.md) {
                    AppTextField(
                        label: "profile.name.firstName.label",
                        placeholder: "profile.name.firstName.placeholder",
                        text: firstNameBinding,
                        kind: .plain,
                        leadingIcon: .person
                    )

                    AppTextField(
                        label: "profile.name.lastName.label",
                        placeholder: "profile.name.lastName.placeholder",
                        text: lastNameBinding,
                        kind: .plain,
                        helper: "profile.name.lastName.helper",
                        leadingIcon: .person
                    )
                }

                Text("profile.name.privacyNote")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.md)
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.xl)
        }
        .background(Color.app.background)
    }

    // MARK: - Subviews

    private var heading: some View {
        VStack(spacing: AppSpacing.xs) {
            Text("profile.step.avatarName.title")
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
            Text("profile.step.avatarName.subtitle")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Bindings

    private var firstNameBinding: Binding<String> {
        Binding(
            get: { viewModel.draft.firstName },
            set: { viewModel.draft.firstName = $0 }
        )
    }

    private var lastNameBinding: Binding<String> {
        Binding(
            get: { viewModel.draft.lastName },
            set: { viewModel.draft.lastName = $0 }
        )
    }

    private var avatarBinding: Binding<Data?> {
        Binding(
            get: { viewModel.draft.avatarImageData },
            set: { viewModel.setAvatar($0) }
        )
    }

    private var initialsPreview: String {
        let first = viewModel.draft.firstName.first.map(String.init) ?? ""
        let last = viewModel.draft.lastName.first.map(String.init) ?? ""
        return (first + last).uppercased()
    }
}

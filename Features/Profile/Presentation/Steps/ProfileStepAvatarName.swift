import SwiftUI

/// Step 1 — avatar picker + first name (2026-12-15: no last name;
/// the name is what the app and, if they share, the feed show).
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

                AppTextField(
                    label: "profile.name.firstName.label",
                    placeholder: "profile.name.firstName.placeholder",
                    text: firstNameBinding,
                    kind: .plain,
                    helper: "profile.name.firstName.helper",
                    leadingIcon: .person
                )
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
            set: { viewModel.draft.firstName = String($0.prefix(UserProfile.firstNameMaxLength)) }
        )
    }

    private var avatarBinding: Binding<Data?> {
        Binding(
            get: { viewModel.draft.avatarImageData },
            set: { viewModel.setAvatar($0) }
        )
    }

    private var initialsPreview: String {
        (viewModel.draft.firstName.first.map(String.init) ?? "").uppercased()
    }
}

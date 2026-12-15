import SwiftUI

/// The bottom sheet that asks a guest to save their records.
///
/// Self-contained rather than a deep link into Settings → Account: the
/// whole point of catching someone at cup ten is that they are one tap from
/// being safe, and sending them off to hunt through a settings tree
/// squanders that. It carries its own `NavigationStack` so the email branch
/// can push `LinkAccountView` without leaving the sheet.
///
/// Height is `.medium` with a large fallback rather than a fitted detent:
/// three provider buttons plus a headline sit comfortably in half a screen,
/// and letting the user drag it up gives the email form room once pushed.
struct GuestUpgradePromptSheet: View {

    let trigger: GuestUpgradePromptPolicy.Trigger
    @Bindable var viewModel: LinkAccountViewModel
    let onDismiss: () -> Void

    @State private var isPresentingEmailForm: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    headline
                    GuestUpgradeOptions(
                        viewModel: viewModel,
                        onEmailTapped: { isPresentingEmailForm = true },
                        identifierPrefix: "guestPrompt"
                    )
                    notNowButton
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.top, AppSpacing.xl)
                .padding(.bottom, AppSpacing.xl)
            }
            .background(Color.app.sheetBackground.ignoresSafeArea())
            .navigationDestination(isPresented: $isPresentingEmailForm) {
                LinkAccountView(viewModel: viewModel)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // A successful link makes the whole sheet moot. The account screen
        // handles the name reconciliation; here we just get out of the way.
        .onChange(of: viewModel.didLink) { _, linked in
            if linked { onDismiss() }
        }
    }

    private var headline: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(app: .deviceOnly)
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.bottom, AppSpacing.xxs)
                .accessibilityHidden(true)

            Text(titleKey)
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("account.guest.prompt.subtitle")
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Names the moment instead of repeating one generic pitch, so the
    /// second and third prompt do not read as the same nag on a timer.
    private var titleKey: LocalizedStringKey {
        switch trigger {
        case .firstAchievement:
            return "account.guest.prompt.title.achievement"
        case .records(let count):
            return "account.guest.prompt.title.records \(count)"
        }
    }

    private var notNowButton: some View {
        Button(action: onDismiss) {
            Text("account.guest.prompt.notNow")
                .font(.app.body)
                .fontWeight(.medium)
                .foregroundStyle(Color.app.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("guestPrompt.notNow")
    }
}

#if DEBUG
#Preview("Guest prompt — records") {
    Color.app.background
        .sheet(isPresented: .constant(true)) {
            GuestUpgradePromptSheet(
                trigger: .records(count: 10),
                viewModel: LinkAccountViewModel(
                    services: GuestUpgradeServices(
                        authService: AuthServiceMock(initialUser: .previewAnonymous),
                        obtainAppleCredential: {
                            .apple(idToken: "preview", rawNonce: "n", fullName: nil)
                        },
                        obtainGoogleCredential: {
                            .google(idToken: "preview", accessToken: nil)
                        }
                    )
                ),
                onDismiss: {}
            )
        }
}
#endif

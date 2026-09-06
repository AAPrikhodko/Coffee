import SwiftUI

/// The three ways a guest can attach a real identity: email, Apple, Google.
///
/// Extracted in C102b so the two surfaces that offer the upgrade — the
/// section in `AccountView` and the prompt sheet that appears after a
/// milestone — cannot drift apart. They differ in framing and in how the
/// email branch is presented, not in what is on offer, and a second copy of
/// three provider buttons is exactly the kind of duplication that ends with
/// one of them quietly missing a provider.
///
/// The email button takes a closure rather than owning its destination
/// because the two hosts route it differently: `AccountView` pushes onto the
/// navigation stack it already lives in, the sheet pushes inside its own.
struct GuestUpgradeOptions: View {

    let viewModel: LinkAccountViewModel
    let onEmailTapped: () -> Void
    /// Prefix for the accessibility identifiers, so UI tests can tell the
    /// account-screen buttons from the sheet's.
    let identifierPrefix: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: AppSpacing.md) {
            AuthProviderButton(
                titleKey: "account.link.email.cta",
                foreground: Color.app.textOnBrand,
                background: Color.app.brandPrimary,
                action: onEmailTapped
            ) {
                Image(app: .email)
                    .font(.system(size: 22, weight: .semibold))
            }
            .accessibilityIdentifier("\(identifierPrefix).linkEmail")

            AuthProviderButton(
                titleKey: "account.link.apple.cta",
                isLoading: viewModel.activeProvider == .apple,
                foreground: appleForeground,
                background: appleBackground,
                action: { Task { await viewModel.linkWithApple() } }
            ) {
                Image(app: .apple)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            }
            .accessibilityIdentifier("\(identifierPrefix).linkApple")

            AuthProviderButton(
                titleKey: "account.link.google.cta",
                isLoading: viewModel.activeProvider == .google,
                foreground: Color.app.textPrimary,
                background: Color.app.surfaceRaised,
                borderColor: Color.app.borderStrong,
                borderWidth: 1,
                action: { Task { await viewModel.linkWithGoogle() } }
            ) {
                Text(verbatim: "G")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Self.googleMark)
            }
            .accessibilityIdentifier("\(identifierPrefix).linkGoogle")

            if let messageKey = viewModel.failureMessageKey {
                InfoBanner(
                    tone: .error,
                    title: messageKey,
                    actionTitle: "common.dismiss",
                    action: { viewModel.dismissFailure() }
                )
            }
        }
    }

    private var appleForeground: Color {
        colorScheme == .dark ? .black : .white
    }

    private var appleBackground: Color {
        colorScheme == .dark ? .white : .black
    }

    static let googleMark = LinearGradient(
        colors: [Color(red: 0.26, green: 0.52, blue: 0.96),
                 Color(red: 0.92, green: 0.26, blue: 0.21),
                 Color(red: 0.98, green: 0.74, blue: 0.02),
                 Color(red: 0.20, green: 0.66, blue: 0.33)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

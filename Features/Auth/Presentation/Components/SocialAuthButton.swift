import SwiftUI

/// Brand-styled button for third-party sign-in providers.
///
/// Apple follows the HIG: solid black background in light mode, white in
/// dark mode, with the Apple logo + "Continue with Apple" label. Google is
/// rendered as a white pill with a subtle border and a coloured "G" glyph
/// because SF Symbols does not ship a Google mark — when C11.5 wires the
/// real GoogleSignIn SDK we will replace the placeholder with the official
/// asset shipped by Google.
///
/// The button owns only its appearance; the actual credential handshake
/// (`ASAuthorizationController`, `GIDSignIn.sharedInstance.signIn(...)`)
/// will be wired in C11.5 and invoked from the parent view's action.
public struct SocialAuthButton: View {

    public enum Provider: Sendable {
        case apple
        case google
    }

    private let provider: Provider
    private let titleKey: LocalizedStringKey
    private let isLoading: Bool
    private let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(
        provider: Provider,
        title: LocalizedStringKey,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) {
        self.provider = provider
        self.titleKey = title
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.sm) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(foreground)
                } else {
                    icon
                        .frame(width: 22, height: 22)
                    Text(titleKey)
                        .font(.app.body)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(foreground)
            .frame(minHeight: 52)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, AppSpacing.lg)
            .background(AppShape.md.fill(backgroundStyle))
            .overlay(AppShape.md.stroke(borderColor, lineWidth: borderWidth))
            .contentShape(AppShape.md)
        }
        .buttonStyle(SocialAuthPressStyle())
        .disabled(isLoading)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityLabel(Text(titleKey))
    }

    // MARK: - Provider specifics

    @ViewBuilder
    private var icon: some View {
        switch provider {
        case .apple:
            Image(app: .apple)
                .resizable()
                .scaledToFit()
        case .google:
            Text(verbatim: "G")
                .font(.system(size: 18, weight: .bold, design: .default))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color(red: 0.26, green: 0.52, blue: 0.96),
                                 Color(red: 0.92, green: 0.26, blue: 0.21),
                                 Color(red: 0.98, green: 0.74, blue: 0.02),
                                 Color(red: 0.20, green: 0.66, blue: 0.33)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
    }

    private var foreground: Color {
        switch provider {
        case .apple:
            return colorScheme == .dark ? .black : .white
        case .google:
            return Color.app.textPrimary
        }
    }

    private var backgroundStyle: Color {
        switch provider {
        case .apple:
            return colorScheme == .dark ? .white : .black
        case .google:
            return Color.app.surfaceRaised
        }
    }

    private var borderColor: Color {
        switch provider {
        case .apple:  return .clear
        case .google: return Color.app.borderStrong
        }
    }

    private var borderWidth: CGFloat {
        provider == .google ? 1 : 0
    }
}

private struct SocialAuthPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

#if DEBUG
#Preview("Social buttons") {
    VStack(spacing: AppSpacing.md) {
        SocialAuthButton(provider: .apple,
                         title: "auth.action.signInWithApple") { }
        SocialAuthButton(provider: .google,
                         title: "auth.action.signInWithGoogle") { }
        SocialAuthButton(provider: .google,
                         title: "auth.action.signInWithGoogle",
                         isLoading: true) { }
    }
    .padding()
    .background(Color.app.background)
}
#endif

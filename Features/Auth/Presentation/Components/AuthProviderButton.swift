import SwiftUI

/// Shared chrome for the three auth-entry buttons (email-aware, Apple,
/// Google). All three share leading-aligned layout, fixed icon size, and
/// the same min height — the only thing that changes between them is the
/// per-provider colour palette and the leading icon view.
///
/// **Why a leaf-level type instead of `AppButton` / `SocialAuthButton`:**
///
/// - `AppButton` centres its content (`HStack(... maxWidth: .infinity)`) and
///   uses `.imageScale(.medium)` for the icon. With three call-sites whose
///   labels have different lengths, the icons end up on three different
///   X-positions — visually misaligned.
/// - `SocialAuthButton` is closer in spirit but is also centre-aligned and
///   has a smaller fixed icon frame (22pt). Bumping every consumer of those
///   shared atoms to leading-aligned would either ripple changes across the
///   app or require a flag-based fork inside the shared component.
///
/// Localising the leading-aligned layout to a screen-specific button keeps
/// the auth screen tidy without poking at design-system internals. Apple's
/// HIG (Sign in with Apple) and Google's brand guidelines are still
/// satisfied — both require the brand mark to be visible at a fixed
/// position with the localised "Sign in / Continue with X" label, and
/// leading-alignment with a 28pt icon slot complies with both.
///
/// C87.3 polish (Variant J refinement).
struct AuthProviderButton<Icon: View>: View {

    private let titleKey: LocalizedStringKey
    private let accessibilityLabelKey: LocalizedStringKey?
    private let isLoading: Bool
    private let foreground: Color
    private let background: AnyShapeStyle
    private let borderColor: Color
    private let borderWidth: CGFloat
    private let action: () -> Void
    private let icon: Icon

    @Environment(\.isEnabled) private var isEnabled: Bool

    /// Fixed leading icon column. Big enough that Apple's logo, Google's "G",
    /// and a `Image(systemName:)` envelope all read at the same visual
    /// weight, and small enough that the row still keeps a comfortable
    /// vertical rhythm at min-height 56pt.
    private static var iconSlot: CGFloat { 28 }

    init(
        titleKey: LocalizedStringKey,
        accessibilityLabelKey: LocalizedStringKey? = nil,
        isLoading: Bool = false,
        foreground: Color,
        background: some ShapeStyle,
        borderColor: Color = .clear,
        borderWidth: CGFloat = 0,
        action: @escaping () -> Void,
        @ViewBuilder icon: () -> Icon
    ) {
        self.titleKey = titleKey
        self.accessibilityLabelKey = accessibilityLabelKey
        self.isLoading = isLoading
        self.foreground = foreground
        self.background = AnyShapeStyle(background)
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.action = action
        self.icon = icon()
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                ZStack {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(foreground)
                    } else {
                        icon
                    }
                }
                .frame(width: Self.iconSlot, height: Self.iconSlot)

                // Balanced layout: icon pinned leading at fixed slot,
                // label optically centred between the icon and a mirror
                // invisible placeholder on the trailing side. Trade-off:
                // labels longer than the available middle column would
                // collide with the placeholder — `lineLimit(1)` +
                // `minimumScaleFactor(0.85)` absorb up to ~17% size loss
                // before any clipping happens (covers RU translations
                // which run ~10-15% wider than EN).
                Spacer(minLength: AppSpacing.sm)

                Text(titleKey)
                    .font(.app.body)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: AppSpacing.sm)

                Color.clear
                    .frame(width: Self.iconSlot, height: Self.iconSlot)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, AppSpacing.lg)
            .frame(minHeight: 56)
            .frame(maxWidth: .infinity)
            .background(AppShape.md.fill(background))
            .overlay(AppShape.md.stroke(borderColor, lineWidth: borderWidth))
            .contentShape(AppShape.md)
        }
        .buttonStyle(AuthProviderPressStyle())
        .disabled(isLoading)
        .opacity(isEnabled ? 1 : 0.5)
        .modifier(ConditionalA11yLabel(key: accessibilityLabelKey))
    }
}

// MARK: - Press style

private struct AuthProviderPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - VoiceOver helper

/// Conditionally overrides the VoiceOver label so the email button can spell
/// out its slash (`Sign in / Sign up` would be read as "Sign in slash sign
/// up" otherwise). Apple/Google buttons leave the label nil and inherit
/// their localised title verbatim.
private struct ConditionalA11yLabel: ViewModifier {
    let key: LocalizedStringKey?

    func body(content: Content) -> some View {
        if let key {
            content.accessibilityLabel(Text(key))
        } else {
            content
        }
    }
}

#if DEBUG
#Preview("Auth provider buttons") {
    VStack(spacing: AppSpacing.md) {
        AuthProviderButton(
            titleKey: "auth.action.continueWithEmail",
            accessibilityLabelKey: "auth.action.continueWithEmail.a11y",
            foreground: Color.app.textOnBrand,
            background: Color.app.brandPrimary,
            action: {}
        ) {
            Image(app: .email)
                .font(.system(size: 22, weight: .semibold))
        }

        AuthProviderButton(
            titleKey: "auth.action.signInWithApple",
            foreground: .white,
            background: Color.black,
            action: {}
        ) {
            Image(app: .apple)
                .resizable()
                .scaledToFit()
        }

        AuthProviderButton(
            titleKey: "auth.action.signInWithGoogle",
            foreground: Color.app.textPrimary,
            background: Color.app.surfaceRaised,
            borderColor: Color.app.borderStrong,
            borderWidth: 1,
            action: {}
        ) {
            Text(verbatim: "G")
                .font(.system(size: 22, weight: .bold))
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
    .padding()
    .background(Color.app.background)
}
#endif

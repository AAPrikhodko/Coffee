import SwiftUI

/// Visual presentation of a single onboarding page.
///
/// Knows nothing about the pager or state machine — given a `WelcomePage`
/// model it renders the hero icon, headline, and supporting copy with
/// consistent spacing. The surrounding `WelcomeView` handles navigation.
struct WelcomePageView: View {
    let page: WelcomePage

    var body: some View {
        VStack(spacing: AppSpacing.xl) {
            Spacer(minLength: 0)
            hero
            Spacer(minLength: 0)
            copy
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var hero: some View {
        ZStack {
            Circle()
                .fill(page.tint.opacity(0.12))
                .frame(width: 220, height: 220)

            Circle()
                .strokeBorder(page.tint.opacity(0.25), lineWidth: 1)
                .frame(width: 260, height: 260)

            Image(app: page.icon)
                .resizable()
                .scaledToFit()
                .foregroundStyle(page.tint)
                .frame(width: 110, height: 110)
                .shadow(color: page.tint.opacity(0.25), radius: 20, x: 0, y: 8)
        }
        .padding(.top, AppSpacing.xxl)
    }

    private var copy: some View {
        VStack(spacing: AppSpacing.md) {
            Text(page.titleKey)
                .font(.app.largeTitle)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(page.descriptionKey)
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppSpacing.sm)
        }
    }
}

#if DEBUG
#Preview("Page 1") {
    WelcomePageView(page: WelcomeStateMachine.defaultPages[0])
        .background(Color.app.background)
}

#Preview("Page 3") {
    WelcomePageView(page: WelcomeStateMachine.defaultPages[2])
        .background(Color.app.background)
}
#endif

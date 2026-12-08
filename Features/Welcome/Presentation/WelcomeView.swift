import SwiftUI

/// Top-level onboarding screen.
///
/// Owns a `WelcomeStateMachine` and drives the paged layout, the custom
/// progress dots, the "Skip" affordance on non-final pages, the primary
/// CTA that flips between "Next" and "Get started", and the "Sign in"
/// fallback on the last page.
///
/// Navigation to Auth happens in `C15` via the router — here we only
/// expose the terminal outcome through the `onOutcome` closure, so the
/// view stays embeddable from previews, the showcase, and the final
/// `AppRouter`.
public struct WelcomeView: View {
    @State private var state: WelcomeStateMachine
    private let onOutcome: (WelcomeStateMachine.Outcome) -> Void

    public init(
        state: WelcomeStateMachine = WelcomeStateMachine(),
        onOutcome: @escaping (WelcomeStateMachine.Outcome) -> Void = { _ in }
    ) {
        self._state = State(initialValue: state)
        self.onOutcome = onOutcome
    }

    public var body: some View {
        analyticsTrackedBody
            .analyticsScreen(.welcome)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        VStack(spacing: 0) {
            header
            pager
            footer
        }
        .background(Color.app.background.ignoresSafeArea())
        .onChange(of: state.outcome) { _, newValue in
            if let newValue { onOutcome(newValue) }
        }
        .animation(.easeInOut(duration: 0.25), value: state.currentIndex)
    }

    // MARK: - Sections

    private var header: some View {
        HStack {
            Text("app.name")
                .font(.app.headline)
                .foregroundStyle(Color.app.brandPrimary)
                .opacity(0.9)

            Spacer()

            if !state.isOnLastPage {
                Button {
                    state.skip()
                } label: {
                    Text("common.skip")
                        .font(.app.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.app.textSecondary)
                        .padding(.horizontal, AppSpacing.sm)
                        .padding(.vertical, AppSpacing.xs)
                }
                .accessibilityLabel(Text("common.skip"))
                .transition(.opacity)
            }
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .animation(.easeInOut(duration: 0.2), value: state.isOnLastPage)
    }

    private var pager: some View {
        TabView(selection: Binding(
            get: { state.currentIndex },
            set: { state.jump(to: $0) }
        )) {
            ForEach(Array(state.pages.enumerated()), id: \.element.id) { index, page in
                // `isActive` lets each `WelcomePageView` rebuild its
                // hero artwork (via internal `.id`) when the user
                // swipes onto it, so the entrance animation
                // replays on every visit. Without this, TabView's
                // carousel pre-renders neighbour pages and their
                // artwork's `.onAppear` fires before the page is
                // visible — leaving subsequent visits showing a
                // static end-state.
                WelcomePageView(
                    page: page,
                    isActive: index == state.currentIndex
                )
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        VStack(spacing: AppSpacing.lg) {
            progressDots

            AppButton.primary(state.primaryCTAKey, size: .large) {
                state.advance()
            }
            .accessibilityIdentifier("welcome.primaryCTA")

            if state.isOnLastPage {
                Button {
                    state.signInInstead()
                } label: {
                    Text("auth.action.alreadyHaveAccount")
                        .font(.app.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.app.brandPrimary)
                        .padding(.vertical, AppSpacing.xs)
                }
                .accessibilityIdentifier("welcome.signInLink")
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.bottom, AppSpacing.xl)
        .padding(.top, AppSpacing.lg)
    }

    // MARK: - Progress dots

    private var progressDots: some View {
        HStack(spacing: AppSpacing.xs) {
            ForEach(0..<state.totalPages, id: \.self) { index in
                Capsule()
                    .fill(index == state.currentIndex
                          ? Color.app.brandPrimary
                          : Color.app.borderSubtle)
                    .frame(width: index == state.currentIndex ? 24 : 8, height: 8)
                    .animation(.spring(response: 0.35, dampingFraction: 0.8),
                               value: state.currentIndex)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("welcome.progress.accessibility"))
        .accessibilityValue(Text(verbatim: "\(state.currentIndex + 1) / \(state.totalPages)"))
    }
}

#if DEBUG
#Preview("Welcome flow") {
    WelcomeView(onOutcome: { outcome in
        print("Welcome outcome: \(outcome)")
    })
}
#endif

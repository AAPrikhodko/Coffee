import SwiftUI

/// Root container for the authentication experience.
///
/// Hosts a `NavigationStack` whose path is driven by `AuthRoute`. Pushes the
/// initial route (e.g. directly into sign-up when the user taps "Get started"
/// at the end of onboarding, or directly into sign-in when they tap the
/// "Already have an account" link) so the welcome flow can hand off without
/// an extra tap. If no initial route is supplied, the entry picker is shown.
///
/// The outer app router (C15) creates this view once per sign-out → sign-in
/// cycle and swaps it for the authenticated UI when `viewModel.sessionState`
/// transitions to `.signedIn`.
public struct AuthFlowView: View {

    @State private var viewModel: AuthFlowViewModel
    @State private var path: [AuthRoute]
    private let appleCoordinator: SignInWithAppleCoordinator?
    private let googleCoordinator: SignInWithGoogleCoordinator?

    public init(
        viewModel: AuthFlowViewModel,
        initialRoute: AuthRoute? = nil,
        appleCoordinator: SignInWithAppleCoordinator? = nil,
        googleCoordinator: SignInWithGoogleCoordinator? = nil
    ) {
        self._viewModel = State(initialValue: viewModel)
        self._path = State(initialValue: initialRoute.map { [$0] } ?? [])
        self.appleCoordinator = appleCoordinator
        self.googleCoordinator = googleCoordinator
    }

    public var body: some View {
        NavigationStack(path: $path) {
            AuthEntryView(
                viewModel: viewModel,
                appleCoordinator: appleCoordinator,
                googleCoordinator: googleCoordinator
            ) { route in
                path.append(route)
            }
            .navigationDestination(for: AuthRoute.self) { route in
                destination(for: route)
            }
        }
        .task {
            await viewModel.start()
        }
    }

    @ViewBuilder
    private func destination(for route: AuthRoute) -> some View {
        switch route {
        case .emailLookup:
            EmailLookupView(viewModel: viewModel) { resolved in
                // Replace the lookup screen with its destination — the user
                // experiences a single forward push rather than a stack of
                // intermediate screens. Back from sign-in / sign-up returns
                // to the entry picker, not back to the (transient) lookup.
                if path.last == .emailLookup {
                    path.removeLast()
                }
                path.append(resolved)
            }
        case .signIn:
            EmailSignInView(viewModel: viewModel)
        case .signUp:
            EmailSignUpView(viewModel: viewModel)
        }
    }
}

#if DEBUG
#Preview("Flow — entry root") {
    AuthFlowView(viewModel: AuthFlowViewModel(authService: AuthServiceMock()))
}

#Preview("Flow — sign up deep link") {
    AuthFlowView(
        viewModel: AuthFlowViewModel(authService: AuthServiceMock()),
        initialRoute: .signUp
    )
}

#Preview("Flow — sign in deep link") {
    AuthFlowView(
        viewModel: AuthFlowViewModel(authService: AuthServiceMock()),
        initialRoute: .signIn
    )
}
#endif

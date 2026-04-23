#if DEBUG
import SwiftUI

/// Developer-only visualisation of `AppRouter`. Not part of the product
/// surface — wired only from the `#if DEBUG` block in `SettingsTabView`.
///
/// Shows the router's current destination + auth state and offers buttons to
/// drive the state machine (sign out, sign in anonymously, toggle the
/// welcome flag) so reviewers can verify routing transitions without
/// rebuilding the real app entry.
struct AppRouterDebugView: View {

    @State private var router: AppRouter
    @State private var authService: AuthServiceMock
    @State private var welcomeStore: InMemoryWelcomeCompletionStore

    init() {
        let service = AuthServiceMock()
        let store = InMemoryWelcomeCompletionStore(hasCompletedWelcome: false)
        self._authService = State(initialValue: service)
        self._welcomeStore = State(initialValue: store)
        self._router = State(initialValue: AppRouter(
            authService: service,
            welcomeStore: store
        ))
    }

    var body: some View {
        List {
            Section("State") {
                LabeledRow(key: "Destination", value: describe(router.destination))
                LabeledRow(key: "Auth state", value: describe(router.authState))
                LabeledRow(
                    key: "Welcome seen",
                    value: welcomeStore.hasCompletedWelcome ? "true" : "false"
                )
            }

            Section("Intents") {
                Button("Mark welcome completed") {
                    router.markWelcomeCompleted()
                }
                .disabled(welcomeStore.hasCompletedWelcome)

                Button("Reset welcome") {
                    router.resetForDebug()
                }

                Button("Sign in anonymously") {
                    Task { try? await authService.signInAnonymously() }
                }

                Button("Sign in (email)") {
                    Task { try? await authService.signInWithEmail("debug@test.app", password: "qwerty12") }
                }

                Button(role: .destructive) {
                    Task { await router.signOut() }
                } label: {
                    Text("Sign out")
                }
                .disabled(router.destination.authenticatedUser == nil)
            }

            Section("Routing truth table") {
                Text("launching ← .initializing")
                Text("welcome ← .signedOut + !hasCompletedWelcome")
                Text("authentication ← .signedOut + hasCompletedWelcome")
                Text("main(user) ← .signedIn(user)")
            }
            .font(.app.footnote)
            .foregroundStyle(Color.app.textSecondary)
        }
        .navigationTitle("AppRouter")
        .task { await router.start() }
    }

    // MARK: - Formatting

    private func describe(_ destination: RootDestination) -> String {
        switch destination {
        case .launching:              return "launching"
        case .welcome:                return "welcome"
        case .authentication:         return "authentication"
        case .main(let user):         return "main(\(user.id))"
        }
    }

    private func describe(_ state: AuthState) -> String {
        switch state {
        case .initializing:           return "initializing"
        case .signedOut:              return "signedOut"
        case .signedIn(let user):     return "signedIn(\(user.id))"
        }
    }
}

// MARK: - Small helper

private struct LabeledRow: View {
    let key: String
    let value: String

    var body: some View {
        HStack {
            Text(key)
                .foregroundStyle(Color.app.textSecondary)
            Spacer()
            Text(value)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(Color.app.textPrimary)
        }
    }
}

#Preview {
    NavigationStack {
        AppRouterDebugView()
    }
}
#endif

#if DEBUG
import SwiftUI

/// Developer-only visualisation of `AppRouter`. Not part of the product
/// surface — wired only from the `#if DEBUG` block in `SettingsTabView`.
///
/// Shows the router's current destination + auth state + profile state
/// and offers buttons to drive the state machine (sign out, sign in
/// anonymously, toggle welcome / permissions flags) so reviewers can
/// verify routing transitions without rebuilding the real app entry.
struct AppRouterDebugView: View {

    @State private var router: AppRouter
    @State private var authService: AuthServiceMock
    @State private var welcomeStore: InMemoryWelcomeCompletionStore
    @State private var permissionsStore: InMemoryPermissionsFlowCompletionStore
    @State private var profileService: UserProfileServiceMock

    init() {
        let service = AuthServiceMock()
        let welcome = InMemoryWelcomeCompletionStore(hasCompletedWelcome: false)
        let permissions = InMemoryPermissionsFlowCompletionStore()
        let profile = UserProfileServiceMock()
        self._authService = State(initialValue: service)
        self._welcomeStore = State(initialValue: welcome)
        self._permissionsStore = State(initialValue: permissions)
        self._profileService = State(initialValue: profile)
        self._router = State(initialValue: AppRouter(
            authService: service,
            welcomeStore: welcome,
            profileService: profile,
            permissionsStore: permissions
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
                LabeledRow(
                    key: "Permissions done",
                    value: permissionsStore.hasCompletedPermissionsFlow ? "true" : "false"
                )
                LabeledRow(
                    key: "Profile",
                    value: router.currentProfile?.displayName ?? "nil"
                )
            }

            Section("Intents") {
                Button("Mark welcome completed") {
                    router.markWelcomeCompleted()
                }
                .disabled(welcomeStore.hasCompletedWelcome)

                Button("Mark permissions completed") {
                    router.markPermissionsCompleted()
                }
                .disabled(permissionsStore.hasCompletedPermissionsFlow)

                Button("Reset flags") {
                    router.resetForDebug()
                }

                Button("Sign in anonymously") {
                    Task { try? await authService.signInAnonymously() }
                }

                Button("Sign in (email)") {
                    Task { try? await authService.signInWithEmail("debug@test.app", password: "qwerty12") }
                }

                Button("Seed profile for current user") {
                    guard case .signedIn(let user) = router.authState else { return }
                    Task {
                        _ = try? await profileService.saveProfile(
                            UserProfile(
                                userID: user.id,
                                firstName: "Debug",
                                lastName: "User",
                                countryCode: "US",
                                baseCurrencyCode: "USD",
                                avatarURL: nil,
                                privacyAcceptedAt: .now,
                                createdAt: .now,
                                updatedAt: .now
                            )
                        )
                    }
                }
                .disabled(router.destination.authenticatedUser == nil)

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
                Text("profileSetup ← .signedIn + profile=nil")
                Text("permissionsFlow ← .signedIn + profile + !permissions")
                Text("main ← .signedIn + profile + permissions")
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
        case .launching:                          return "launching"
        case .welcome:                            return "welcome"
        case .authentication:                     return "authentication"
        case .profileSetup(let user):             return "profileSetup(\(user.id))"
        case .permissionsFlow(let user, _):       return "permissionsFlow(\(user.id))"
        case .main(let user, _):                  return "main(\(user.id))"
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

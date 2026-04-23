//
//  CoffeeApp.swift
//  Coffee
//
//  Created by Andrei on 25.01.2025.
//

import SwiftUI
import Firebase
import GoogleSignIn

@main
struct CoffeeApp: App {
    @State private var container: ServiceContainer
    @State private var router: AppRouter
    private let appleCoordinator: SignInWithAppleCoordinator
    private let googleCoordinator: SignInWithGoogleCoordinator?

    // Legacy view models are kept alive for DEBUG access to the old
    // tabbed experience until the data layer is rewritten in Phase 2.
    // Production flows never touch them.
    @State private var legacyAuthViewModel = AuthViewModel()
    @State private var legacyRecordsViewModel: RecordsViewModel

    init() {
        FirebaseApp.configure()

        let container = ServiceContainer.live()
        let router = AppRouter(
            authService: container.authService,
            welcomeStore: container.welcomeStore,
            profileService: container.userProfileService,
            permissionsStore: container.permissionsStore
        )

        self._container = State(initialValue: container)
        self._router = State(initialValue: router)
        self.appleCoordinator = SignInWithAppleCoordinator()
        // The Google coordinator throws when CLIENT_ID is missing from the
        // plist. We degrade to `nil` in that case — the Google provider
        // button will remain hidden until the plist is fixed.
        self.googleCoordinator = try? SignInWithGoogleCoordinator()

        // Seed legacy records VM with a placeholder — the legacy tabs are
        // only reachable via the debug menu and re-wire themselves on
        // real sign-in through their own observation of `AuthViewModel`.
        let dummyUser = User(
            id: UUID(),
            firstName: "",
            lastName: "",
            avatarURL: nil,
            country: "",
            registrationDate: Date(),
            favoriteDrink: nil,
            achievements: []
        )
        self._legacyRecordsViewModel = State(initialValue: RecordsViewModel(user: dummyUser))
    }

    var body: some Scene {
        WindowGroup {
            RootView(
                container: container,
                router: router,
                appleCoordinator: appleCoordinator,
                googleCoordinator: googleCoordinator
            )
            .environment(router)
            .environment(legacyAuthViewModel)
            .environment(legacyRecordsViewModel)
            .onOpenURL { url in
                // Route OAuth callbacks (Google) back into the SDK so the
                // pending sign-in continuation resolves. No-op for other URLs.
                _ = GIDSignIn.sharedInstance.handle(url)
            }
        }
    }
}

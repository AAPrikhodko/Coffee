//
//  CoffeeApp.swift
//  Coffee
//
//  Created by Andrei on 25.01.2025.
//

import SwiftUI
import Firebase
import FirebaseFirestore
import GoogleSignIn

@main
struct CoffeeApp: App {
    // C146a: APNs token for FCM, pushes shown while the app is open.
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    @State private var container: ServiceContainer
    @State private var router: AppRouter
    private let appleCoordinator: SignInWithAppleCoordinator
    private let googleCoordinator: SignInWithGoogleCoordinator?

    init() {
        // App Check must be in place before Firebase starts sending requests.
        CoffeeAppCheckProviderFactory.install()
        FirebaseApp.configure()
        Self.configureFirestore()

        let container = ServiceContainer.live()
        // Analytics ships disabled via `FIREBASE_ANALYTICS_COLLECTION_ENABLED`
        // in the Info.plist, so this is what turns it on — for a user
        // who has agreed, or one outside the EEA and the UK who has not
        // opted out. Runs before any screen so no event can precede the
        // decision.
        container.analyticsConsent.applyStoredDecision()
        TipsCenter.configure()

        let router = AppRouter(
            authService: container.authService,
            welcomeStore: container.welcomeStore,
            profileService: container.userProfileService,
            permissionsStore: container.permissionsStore
        )

        self._container = State(initialValue: container)
        self._router = State(initialValue: router)
        self.appleCoordinator = SignInWithAppleCoordinator()
        // The Google coordinator throws when CLIENT_ID is missing from
        // the plist. We degrade to `nil` in that case — the Google
        // provider button stays hidden until the plist is fixed.
        self.googleCoordinator = try? SignInWithGoogleCoordinator()
    }

    /// Pins Firestore's cache to a known shape so the offline
    /// behaviour the app relies on (records visible without network,
    /// writes queued and replayed) is configuration rather than
    /// an SDK default we hope stays the same.
    ///
    /// Must run after `FirebaseApp.configure()` and before any
    /// `Firestore.firestore()` call elsewhere — the SDK locks its
    /// settings on first use.
    private static func configureFirestore() {
        let firestore = Firestore.firestore()
        let settings = firestore.settings
        // 100 MiB. Coffee records are tiny (≈400 bytes each) so this
        // is room for ~250k records in cache before eviction kicks in
        // — far beyond what any one user generates.
        settings.cacheSettings = PersistentCacheSettings(
            sizeBytes: NSNumber(value: 100 * 1024 * 1024)
        )
        firestore.settings = settings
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
            .environment(\.analytics, container.analytics)
            .task {
                // C103c: GA4 user id + is_guest / login_method follow auth.
                await AnalyticsIdentitySync.run(
                    authService: container.authService,
                    analytics: container.analytics
                )
            }
            .onOpenURL { url in
                // Route OAuth callbacks (Google) back into the SDK so
                // the pending sign-in continuation resolves. No-op for
                // other URLs.
                _ = GIDSignIn.sharedInstance.handle(url)
            }
        }
    }
}

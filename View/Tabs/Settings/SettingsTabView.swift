//
//  SettingsTabView.swift
//  Coffee
//
//  Created by Andrei on 25.01.2025.
//
//  Placeholder implementation. The production Settings screen will be
//  built in Phase 7. For now this view only hosts debug-only entry points
//  (Design System showcase) so they can be reached in a real build.
//

import SwiftUI

struct SettingsTabView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("The production Settings screen will be built in Phase 7.")
                        .font(.app.subheadline)
                        .foregroundStyle(Color.app.textSecondary)
                }

                #if DEBUG
                Section("Developer") {
                    NavigationLink {
                        DesignSystemShowcase()
                    } label: {
                        Label("Design System Showcase", app: .sparkle)
                    }

                    NavigationLink {
                        WelcomeView { outcome in
                            print("[DEBUG] Welcome preview outcome: \(outcome)")
                        }
                        .navigationBarBackButtonHidden(false)
                    } label: {
                        Label("Welcome Flow Preview", app: .tabHome)
                    }

                    NavigationLink {
                        AuthFlowView(
                            viewModel: AuthFlowViewModel(authService: AuthServiceMock())
                        )
                    } label: {
                        Label("Auth Flow — Entry", app: .personCircle)
                    }

                    NavigationLink {
                        AuthFlowView(
                            viewModel: AuthFlowViewModel(authService: AuthServiceMock()),
                            initialRoute: .signIn
                        )
                    } label: {
                        Label("Auth Flow — Sign In", app: .signOut)
                    }

                    NavigationLink {
                        AuthFlowView(
                            viewModel: AuthFlowViewModel(authService: AuthServiceMock()),
                            initialRoute: .signUp
                        )
                    } label: {
                        Label("Auth Flow — Sign Up", app: .add)
                    }

                    NavigationLink {
                        // Apple/Google coordinators are created lazily here;
                        // `SignInWithGoogleCoordinator` throws if the plist
                        // lacks a CLIENT_ID, in which case we silently fall
                        // back to `nil` and the button uses the mock credential.
                        AuthFlowView(
                            viewModel: AuthFlowViewModel(authService: FirebaseAuthService()),
                            appleCoordinator: SignInWithAppleCoordinator(),
                            googleCoordinator: try? SignInWithGoogleCoordinator()
                        )
                    } label: {
                        Label("Auth Flow — Firebase (live)", app: .globe)
                    }

                    NavigationLink {
                        AppRouterDebugView()
                    } label: {
                        Label("App Router — Debug", app: .sparkle)
                    }

                    NavigationLink {
                        ProfileSetupView(
                            viewModel: ProfileSetupViewModel(
                                userID: "debug-user",
                                profileService: UserProfileServiceMock(),
                                onCompleted: { profile in
                                    print("[DEBUG] Profile completed: \(profile)")
                                }
                            )
                        )
                    } label: {
                        Label("Profile Setup — Wizard", app: .personCircle)
                    }

                    NavigationLink {
                        PermissionsFlowView(
                            viewModel: PermissionsFlowViewModel(
                                locationService: LiveLocationPermissionService(),
                                notificationService: LiveNotificationPermissionService(),
                                onCompleted: {
                                    print("[DEBUG] Permissions flow finished")
                                }
                            )
                        )
                    } label: {
                        Label("Permissions — Live", app: .locationOn)
                    }

                    NavigationLink {
                        PermissionsFlowView(
                            viewModel: PermissionsFlowViewModel(
                                locationService: LocationPermissionServiceMock(),
                                notificationService: NotificationPermissionServiceMock(),
                                onCompleted: {
                                    print("[DEBUG] Permissions flow finished (mock)")
                                }
                            )
                        )
                    } label: {
                        Label("Permissions — Mock", app: .bell)
                    }

                    NavigationLink {
                        let container = ServiceContainer.preview()
                        let router = AppRouter(
                            authService: container.authService,
                            welcomeStore: container.welcomeStore,
                            profileService: container.userProfileService,
                            permissionsStore: container.permissionsStore
                        )
                        RootView(container: container, router: router)
                    } label: {
                        Label("Root Flow — Mock end-to-end", app: .sparkle)
                    }

                    NavigationLink {
                        AuthView()
                    } label: {
                        Label("Legacy AuthView (Phase 2 replacement)", app: .back)
                    }
                }
                #endif
            }
            .navigationTitle("Settings")
        }
    }
}

#Preview {
    SettingsTabView()
}

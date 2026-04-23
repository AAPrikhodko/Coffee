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

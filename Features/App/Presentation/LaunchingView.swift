import SwiftUI

/// Splash screen shown while the router is awaiting the first
/// `AuthState` emission from Firebase. Visible only for a few hundred
/// milliseconds on cold launch with a cached session, and indefinitely
/// when Firebase is unreachable.
///
/// Kept deliberately spartan: a brand-tinted icon, the app name, and a
/// soft progress indicator. Avoid any animation that would feel wrong if
/// the resolver lands within a single frame.
struct LaunchingView: View {

    var body: some View {
        ZStack {
            Color.app.background
                .ignoresSafeArea()

            VStack(spacing: AppSpacing.xl) {
                logo

                ProgressView()
                    .controlSize(.regular)
                    .tint(Color.app.brandPrimary)
            }
        }
    }

    private var logo: some View {
        VStack(spacing: AppSpacing.md) {
            ZStack {
                Circle()
                    .fill(Color.app.brandPrimary.opacity(0.12))
                    .frame(width: 120, height: 120)
                Image(app: .tabHome)
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }

            Text("app.name")
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
        }
    }
}

#if DEBUG
#Preview {
    LaunchingView()
}
#endif

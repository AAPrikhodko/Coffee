import SwiftUI

/// "A new version is out": update now or later. In the colours of the
/// award screen, dark over the light theme and cream over the dark one,
/// so it never blends with the page behind it.
struct AppUpdateSheet: View {

    let offer: AppUpdateOffer
    let channel: AppUpdateChannel
    let onDismiss: () -> Void

    @State private var height: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                AppUpdateHeadline(titleKey: "update.title", text: offer.text, isOnBrand: true)
                VStack(spacing: AppSpacing.sm) {
                    AppUpdateButton(channel: channel, isOnBrand: true, onOpened: onDismiss)
                    Button(action: onDismiss) {
                        Text("update.later")
                            .font(.app.bodyEmphasized)
                            .foregroundStyle(Color.app.textOnBrand.opacity(0.85))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("update.later")
                }
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.top, AppSpacing.xxl)
            .padding(.bottom, AppSpacing.md)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationBackground {
            LinearGradient(
                colors: [Color.app.brandPrimary, Color.app.brandSecondary],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .analyticsScreen(.appUpdate)
    }
}

/// Covers the whole app when the installed build may no longer be used.
struct AppUpdateRequiredView: View {

    let offer: AppUpdateOffer
    let channel: AppUpdateChannel

    var body: some View {
        VStack(spacing: AppSpacing.xl) {
            Spacer()
            AppUpdateHeadline(titleKey: "update.required.title", text: offer.text, fallbackKey: "update.required.text")
            Spacer()
            AppUpdateButton(channel: channel, onOpened: {})
        }
        .padding(AppSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.app.background.ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
        .analyticsScreen(.appUpdate)
    }
}

private struct AppUpdateHeadline: View {
    let titleKey: LocalizedStringKey
    let text: String?
    var fallbackKey: LocalizedStringKey = "update.text"
    var isOnBrand = false

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(app: .update)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.app.textOnAccent)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Color.app.brandAccent))
                .padding(.bottom, AppSpacing.sm)
                .accessibilityHidden(true)

            Text(titleKey)
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(isOnBrand ? Color.app.textOnBrand : Color.app.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            (text.map { Text(verbatim: $0) } ?? Text(fallbackKey))
                .font(.app.body)
                .foregroundStyle(isOnBrand ? Color.app.textOnBrand.opacity(0.85) : Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AppUpdateButton: View {
    let channel: AppUpdateChannel
    var isOnBrand = false
    let onOpened: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if isOnBrand {
                // As the button on the award screen, same gradient.
                Button(action: openStore) {
                    Text("update.action")
                        .font(.app.bodyEmphasized)
                        .foregroundStyle(Color.app.brandPrimary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(AppShape.md.fill(Color.app.textOnBrand))
                }
                .buttonStyle(.plain)
            } else {
                AppButton("update.action", variant: .primary, size: .large, action: openStore)
            }
        }
        .accessibilityIdentifier("update.action")
    }

    private func openStore() {
        switch channel {
        case .appStore:
            openURL(AppLinks.appStoreProductURL)
        case .testFlight:
            openURL(AppLinks.testFlightAppURL) { opened in
                if !opened { openURL(AppLinks.testFlightWebURL) }
            }
        }
        onOpened()
    }
}

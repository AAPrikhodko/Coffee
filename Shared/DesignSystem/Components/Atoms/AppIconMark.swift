import SwiftUI

/// The app icon as an in-app brand mark (launch, Contact us, Settings
/// footer). `AppIcon.appiconset` can't be loaded with `Image(_:)`, so
/// the `AppIconMark` image set carries 360 px copies of the light and
/// dark icons; re-export them when the icon changes.
struct AppIconMark: View {

    var size: CGFloat = 88

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * Self.cornerRatio, style: .continuous)
        Image("AppIconMark")
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.app.borderSubtle, lineWidth: 0.5))
            .accessibilityHidden(true)
    }

    /// Home Screen icon corner radius relative to its side.
    private static let cornerRatio: CGFloat = 0.2237
}

#if DEBUG
#Preview {
    HStack(spacing: AppSpacing.lg) {
        AppIconMark(size: 64)
        AppIconMark()
        AppIconMark(size: 120)
    }
    .padding()
}
#endif

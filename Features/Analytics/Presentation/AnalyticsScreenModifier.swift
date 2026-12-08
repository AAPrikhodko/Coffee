import SwiftUI

extension EnvironmentValues {
    /// Analytics sink for views (C103c). Injected once at the root by
    /// `CoffeeApp`; previews keep the no-op default.
    @Entry var analytics: any AnalyticsService = NoopAnalyticsService()
}

extension View {
    /// Reports a GA4 `screen_view` each time this view appears (C103c).
    func analyticsScreen(_ screen: AnalyticsScreen) -> some View {
        modifier(AnalyticsScreenModifier(screen: screen))
    }
}

private struct AnalyticsScreenModifier: ViewModifier {
    @Environment(\.analytics) private var analytics
    let screen: AnalyticsScreen

    func body(content: Content) -> some View {
        content.onAppear { analytics.logScreen(screen) }
    }
}

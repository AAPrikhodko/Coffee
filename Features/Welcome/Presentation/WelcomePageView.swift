import SwiftUI

/// Visual presentation of a single onboarding page.
///
/// Knows nothing about the pager or state machine — given a
/// `WelcomePage` model it dispatches on `page.kind` to render the
/// matching hero artwork (cups stack / globe / donut chart /
/// medals / privacy lock), then lays out the title + description
/// underneath. The surrounding `WelcomeView` handles navigation,
/// progress dots, the skip button, and the bottom CTA.
///
/// Phase 8.5 / C99 redesign
/// ------------------------
///
/// Pre-C99 each page rendered a single SF Symbol on a tinted disc.
/// C99 ("Welcome v2") replaces that with five hand-crafted
/// animated artworks (`Features/Welcome/Presentation/Artwork/*`)
/// that introduce specific product surfaces — Cups → records,
/// Globe → GeoMap, Donut → Charts, Medals → Achievements, Lock →
/// privacy. The dispatch happens here in a single `switch` so the
/// compiler enforces every `WelcomePageArtwork` case has a view
/// wired up.
///
/// Per-page background tint
/// ------------------------
///
/// A subtle radial gradient at ~6% opacity drawn behind the hero
/// makes each swipe feel like a distinct moment instead of "same
/// background, different glyph". Apple Setup Assistant uses the
/// same idiom on the "What's New in iOS X" first-launch flow.
struct WelcomePageView: View {
    let page: WelcomePage
    /// `true` while this page is the one the user is currently
    /// looking at in the pager. Drives the artwork's `.id`-based
    /// rebuild so each visit replays the entrance animation
    /// instead of showing a static end-state on swipe-back.
    /// Defaults to `true` so existing call sites (previews,
    /// snapshot tests) get the same behaviour they did before
    /// C99 — no need to thread the prop through unless you care
    /// about replay-on-revisit specifically.
    let isActive: Bool

    init(page: WelcomePage, isActive: Bool = true) {
        self.page = page
        self.isActive = isActive
    }

    var body: some View {
        ZStack {
            backgroundTint
            VStack(spacing: AppSpacing.xl) {
                Spacer(minLength: 0)
                hero
                Spacer(minLength: 0)
                copy
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppSpacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Per-page subtle radial wash. Drawn behind everything else
    /// so the artwork's own colours stay primary; the wash only
    /// affects the negative space around the hero. Opacity is
    /// intentionally low (~0.07 at centre, fades to 0) so it never
    /// fights the title text.
    private var backgroundTint: some View {
        RadialGradient(
            colors: [page.tint.opacity(0.07), Color.clear],
            center: .center,
            startRadius: 0,
            endRadius: 360
        )
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Dispatches on the page's artwork kind. Each artwork is
    /// self-contained — it owns its own `TimelineView`, halo
    /// composition, and Reduce Motion fallback. The switch is
    /// exhaustive so adding a sixth artwork case forces a compile
    /// error here until it's wired up.
    ///
    /// `.id` flips between an "active" and "inactive" sentinel so
    /// that each time the page becomes active, SwiftUI rebuilds
    /// the artwork view from scratch — re-running its `.onAppear`
    /// and replaying the entrance animation. Without this, the
    /// `TabView(.page)` carousel pre-loads neighbour pages so the
    /// artwork's first appearance happens *before* the user can
    /// see it, leaving them with a static end-state on swipe.
    @ViewBuilder
    private var hero: some View {
        Group {
            switch page.kind {
            case .cupsStack:
                WelcomeCupsStackArtwork(tint: page.tint)
            case .globe:
                WelcomeGlobeArtwork(tint: page.tint)
            case .donutChart:
                WelcomeDonutChartArtwork(tint: page.tint)
            case .medals:
                WelcomeMedalsArtwork(tint: page.tint)
            case .privacyLock:
                WelcomePrivacyLockArtwork(tint: page.tint)
            }
        }
        .id(isActive ? "active-\(page.id)" : "inactive-\(page.id)")
    }

    private var copy: some View {
        VStack(spacing: AppSpacing.md) {
            Text(page.titleKey)
                .font(.app.largeTitle)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(page.descriptionKey)
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppSpacing.sm)
        }
    }
}

#if DEBUG
#Preview("Page 1 — cups") {
    WelcomePageView(page: WelcomeStateMachine.defaultPages[0])
        .background(Color.app.background)
}

#Preview("Page 3 — donut") {
    WelcomePageView(page: WelcomeStateMachine.defaultPages[2])
        .background(Color.app.background)
}

#Preview("Page 5 — privacy") {
    WelcomePageView(page: WelcomeStateMachine.defaultPages[4])
        .background(Color.app.background)
}
#endif

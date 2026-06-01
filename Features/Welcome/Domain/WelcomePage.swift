import Foundation
import SwiftUI

/// Copy and artwork metadata for a single onboarding page.
///
/// Instances are built on the fly by `WelcomeStateMachine.pages` so
/// that the order and length of the onboarding sequence is data-
/// driven — adding or reordering pages requires no view changes.
///
/// Phase 8.5 / C99
/// ---------------
///
/// Welcome v2 replaces the original "one SF Symbol per page" model
/// with five hand-crafted animated artwork compositions. Each page
/// declares its `kind` (an enum that names the artwork view to
/// render) instead of an `AppIcon`; the tint stays as a brand-
/// accent fallback that the artwork can opt to use for halos /
/// background washes / decorative elements.
///
/// Why an enum (and not e.g. a `View` closure)
/// -------------------------------------------
///
/// 1. **Equatable + Identifiable for free** — `WelcomePage`
///    instances need to round-trip through `TabView(selection:)`
///    bindings and through unit-test fixtures, both of which need
///    cheap equality.
/// 2. **Single source of truth** — adding a sixth page = adding
///    one case + one switch arm in `WelcomePageView`. The compiler
///    forces the artwork wiring to stay exhaustive.
/// 3. **Previewable in isolation** — every artwork view is a self-
///    contained `View` rendered from the same enum case the prod
///    pager uses, so previews / snapshots match runtime exactly.
///
/// Not `Sendable` because `LocalizedStringKey` is not `Sendable`.
/// This value is only ever read from the main actor (the onboarding
/// view), so cross-actor transfer is not a concern.
public struct WelcomePage: Identifiable, Equatable {
    public let id: Int
    /// Artwork composition rendered as the hero of this page. The
    /// view layer dispatches on this in a single switch.
    public let kind: WelcomePageArtwork
    /// Brand accent passed through to the artwork. Most artworks
    /// pick their own palette (donut chart needs 5 hues, medals
    /// need gold/silver/bronze) but use `tint` for ambient halos
    /// or background washes.
    public let tint: Color
    public let titleKey: LocalizedStringKey
    public let descriptionKey: LocalizedStringKey

    public init(
        id: Int,
        kind: WelcomePageArtwork,
        tint: Color,
        titleKey: LocalizedStringKey,
        descriptionKey: LocalizedStringKey
    ) {
        self.id = id
        self.kind = kind
        self.tint = tint
        self.titleKey = titleKey
        self.descriptionKey = descriptionKey
    }

    public static func == (lhs: WelcomePage, rhs: WelcomePage) -> Bool {
        lhs.id == rhs.id && lhs.kind == rhs.kind
    }
}

// MARK: - Artwork kind

/// Names the per-page hero artwork. Each case maps 1:1 to a
/// `View` in `Features/Welcome/Presentation/Artwork/`.
///
/// Why a flat enum (and not a `View`-typed property)
/// -------------------------------------------------
///
/// `View` is an opaque associated type — storing it inside an
/// `Equatable Identifiable` value type would require type erasure
/// (`AnyView`) and break compile-time exhaustiveness on the view
/// dispatch. Keeping the enum dumb-and-flat lets `WelcomePage`
/// stay value-typed, lets the state machine ship deterministic
/// fixtures, and keeps the dispatch in `WelcomePageView` a single
/// `switch` the compiler enforces is exhaustive.
public enum WelcomePageArtwork: Equatable, Hashable, Sendable {
    /// Page 1 — three coffee cups stacked diagonally, each
    /// springing in with its own steam wisp on top. Sets the
    /// "tracking your coffee" frame for the rest of the flow.
    case cupsStack
    /// Page 2 — globe glyph with deterministic pulsing pin dots
    /// drifting around the surface. Surfaces the country / map
    /// dimension of the product (GeoMap tab).
    case globe
    /// Page 3 — donut chart with five brand-tinted arcs sweeping
    /// in sequentially, plus a centred percentage that ticks 0 →
    /// 100. Hints at the Charts tab without copying its layout.
    case donutChart
    /// Page 4 — three medal discs (gold / silver / bronze) with
    /// staggered entrance + sparkle drift recycled from
    /// `UnlockCelebrationView`. Leads naturally into the
    /// achievements feature.
    case medals
    /// Page 5 — lock with a soft brand halo + a couple of
    /// decorative shield outlines. Closes the flow on the privacy
    /// promise ("your coffee, your data").
    case privacyLock
}

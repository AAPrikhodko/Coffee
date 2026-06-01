import Foundation
import Observation
import SwiftUI

/// Drives the onboarding pager: current index, navigation, and the terminal
/// outcome that the app router consumes.
///
/// The state machine is intentionally decoupled from any view — `WelcomeView`
/// reads its published state and calls the mutating methods. This lets us
/// unit-test the progression logic in isolation (C17).
///
/// Not annotated `@MainActor` so that SwiftUI can construct a default instance
/// inline from a non-isolated default parameter. Mutations always originate
/// from UI callbacks (already on the main thread), so we don't need explicit
/// actor isolation here — the `@Observable` macro handles observation.
@Observable
public final class WelcomeStateMachine {
    /// How the user finished the welcome sequence. `nil` while still browsing.
    public enum Outcome: Equatable, Sendable {
        /// User tapped the final CTA — router should route to sign-up.
        case continueToSignUp
        /// User tapped "Already have an account?" — router should route to sign-in.
        case continueToSignIn
        /// User tapped Skip on any pre-final page — router should route to
        /// sign-up but may log a separate analytics event.
        case skipped
    }

    public let pages: [WelcomePage]
    public private(set) var currentIndex: Int = 0
    public private(set) var outcome: Outcome?

    public init(pages: [WelcomePage] = WelcomeStateMachine.defaultPages) {
        self.pages = pages
    }

    // MARK: - Derived state

    public var totalPages: Int { pages.count }
    public var currentPage: WelcomePage { pages[currentIndex] }
    public var isOnFirstPage: Bool { currentIndex == 0 }
    public var isOnLastPage: Bool { currentIndex == pages.count - 1 }
    public var isFinished: Bool { outcome != nil }

    /// Label for the primary CTA — "Next" on intermediate pages, "Get started"
    /// on the final page.
    public var primaryCTAKey: LocalizedStringKey {
        isOnLastPage ? "welcome.action.getStarted" : "welcome.action.next"
    }

    // MARK: - Mutations

    public func advance() {
        if isOnLastPage {
            outcome = .continueToSignUp
        } else {
            currentIndex += 1
        }
    }

    public func goBack() {
        guard !isOnFirstPage else { return }
        currentIndex -= 1
    }

    /// Used by SwiftUI page indicator's two-way binding.
    public func jump(to index: Int) {
        guard pages.indices.contains(index) else { return }
        currentIndex = index
    }

    public func skip() {
        outcome = .skipped
    }

    public func signInInstead() {
        outcome = .continueToSignIn
    }

    /// Resets state back to the first page. Primarily for previews / tests —
    /// production router discards the instance once `outcome` is set.
    public func reset() {
        currentIndex = 0
        outcome = nil
    }
}

// MARK: - Default content

public extension WelcomeStateMachine {
    /// Five-page sequence introduced in Phase 8.5 / C99 (Welcome v2):
    /// Track → Travel → Discover → Achieve → Trust. Tints come from
    /// the "Paper & Gold" palette and seed each artwork's ambient
    /// halo without dictating its primary palette (medals need gold
    /// / silver / bronze, donut chart needs five hues — those views
    /// pick locally).
    ///
    /// IDs are stable + monotonic (0…4) so persisted "last seen
    /// page" values from earlier builds (3 pages) never collide
    /// with newly introduced pages — the new flow always restarts
    /// from page 0 anyway when shown.
    static let defaultPages: [WelcomePage] = [
        WelcomePage(
            id: 0,
            kind: .cupsStack,
            tint: Color.app.brandPrimary,
            titleKey: "welcome.page.cups.title",
            descriptionKey: "welcome.page.cups.description"
        ),
        WelcomePage(
            id: 1,
            kind: .globe,
            tint: Color.app.brandSecondary,
            titleKey: "welcome.page.globe.title",
            descriptionKey: "welcome.page.globe.description"
        ),
        WelcomePage(
            id: 2,
            kind: .donutChart,
            tint: Color.app.brandAccent,
            titleKey: "welcome.page.donut.title",
            descriptionKey: "welcome.page.donut.description"
        ),
        WelcomePage(
            id: 3,
            kind: .medals,
            tint: Color.app.brandAccent,
            titleKey: "welcome.page.medals.title",
            descriptionKey: "welcome.page.medals.description"
        ),
        WelcomePage(
            id: 4,
            kind: .privacyLock,
            tint: Color.app.brandPrimary,
            titleKey: "welcome.page.privacy.title",
            descriptionKey: "welcome.page.privacy.description"
        )
    ]
}

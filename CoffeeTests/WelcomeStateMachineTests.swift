import XCTest
import SwiftUI
@testable import Coffee

final class WelcomeStateMachineTests: XCTestCase {

    private func makePages(_ count: Int) -> [WelcomePage] {
        // C99 — `WelcomePage` no longer carries an `AppIcon`; the
        // page now declares an artwork `kind`. We cycle through
        // the five available kinds so each fixture page is
        // deterministically distinct in tests that compare
        // `pages.map(\.kind)` (none today, kept for forward-
        // compat).
        let allKinds: [WelcomePageArtwork] = [
            .cupsStack, .globe, .donutChart, .medals, .privacyLock
        ]
        return (0..<count).map { i in
            WelcomePage(
                id: i,
                kind: allKinds[i % allKinds.count],
                tint: .black,
                titleKey: LocalizedStringKey("title.\(i)"),
                descriptionKey: LocalizedStringKey("desc.\(i)")
            )
        }
    }

    func test_initialState_firstPageNoOutcome() {
        let machine = WelcomeStateMachine(pages: makePages(3))
        XCTAssertEqual(machine.currentIndex, 0)
        XCTAssertTrue(machine.isOnFirstPage)
        XCTAssertFalse(machine.isOnLastPage)
        XCTAssertNil(machine.outcome)
        XCTAssertFalse(machine.isFinished)
    }

    func test_advance_movesForward_untilLastPage() {
        let machine = WelcomeStateMachine(pages: makePages(3))
        machine.advance()
        XCTAssertEqual(machine.currentIndex, 1)
        machine.advance()
        XCTAssertEqual(machine.currentIndex, 2)
        XCTAssertTrue(machine.isOnLastPage)
        XCTAssertNil(machine.outcome)
    }

    func test_advance_onLastPage_setsContinueToSignUpOutcome() {
        let machine = WelcomeStateMachine(pages: makePages(2))
        machine.advance() // -> page 2 (last)
        XCTAssertTrue(machine.isOnLastPage)
        machine.advance() // -> outcome
        XCTAssertEqual(machine.outcome, .continueToSignUp)
        XCTAssertTrue(machine.isFinished)
        // Index must not overflow.
        XCTAssertEqual(machine.currentIndex, 1)
    }

    func test_goBack_notBelowZero() {
        let machine = WelcomeStateMachine(pages: makePages(3))
        machine.goBack()
        XCTAssertEqual(machine.currentIndex, 0)
        machine.advance()
        machine.goBack()
        XCTAssertEqual(machine.currentIndex, 0)
    }

    func test_jump_ignoresOutOfRange() {
        let machine = WelcomeStateMachine(pages: makePages(3))
        machine.jump(to: 2)
        XCTAssertEqual(machine.currentIndex, 2)
        machine.jump(to: 99)
        XCTAssertEqual(machine.currentIndex, 2)
        machine.jump(to: -1)
        XCTAssertEqual(machine.currentIndex, 2)
    }

    func test_skip_setsSkippedOutcome() {
        let machine = WelcomeStateMachine(pages: makePages(3))
        machine.skip()
        XCTAssertEqual(machine.outcome, .skipped)
        XCTAssertTrue(machine.isFinished)
    }

    func test_signInInstead_setsContinueToSignInOutcome() {
        let machine = WelcomeStateMachine(pages: makePages(3))
        machine.signInInstead()
        XCTAssertEqual(machine.outcome, .continueToSignIn)
    }

    func test_reset_returnsToInitialState() {
        let machine = WelcomeStateMachine(pages: makePages(3))
        machine.advance()
        machine.skip()
        machine.reset()
        XCTAssertEqual(machine.currentIndex, 0)
        XCTAssertNil(machine.outcome)
    }

    func test_defaultPages_produceFivePagerInstance() {
        // Phase 8.5 / C99 — Welcome v2 grew from 3 generic SF
        // Symbol pages to 5 hand-crafted animated artworks
        // (cups → globe → donut → medals → privacy).
        let machine = WelcomeStateMachine()
        XCTAssertEqual(machine.totalPages, 5)
        XCTAssertEqual(machine.pages.map(\.id), [0, 1, 2, 3, 4])
        XCTAssertEqual(
            machine.pages.map(\.kind),
            [.cupsStack, .globe, .donutChart, .medals, .privacyLock],
            "Default page order is part of the welcome script — guarded by this test so a copy/paste reorder fails loudly."
        )
    }
}

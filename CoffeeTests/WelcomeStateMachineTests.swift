import XCTest
import SwiftUI
@testable import Coffee

final class WelcomeStateMachineTests: XCTestCase {

    private func makePages(_ count: Int) -> [WelcomePage] {
        (0..<count).map {
            WelcomePage(
                id: $0,
                icon: .tabHome,
                tint: .black,
                titleKey: LocalizedStringKey("title.\($0)"),
                descriptionKey: LocalizedStringKey("desc.\($0)")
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

    func test_defaultPages_produceThreePagerInstance() {
        let machine = WelcomeStateMachine()
        XCTAssertEqual(machine.totalPages, 3)
        XCTAssertEqual(machine.pages.map(\.id), [0, 1, 2])
    }
}

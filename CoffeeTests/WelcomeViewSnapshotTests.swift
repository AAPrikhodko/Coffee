import XCTest
import SwiftUI
import SnapshotTesting
@testable import Coffee

/// Visual regression baselines for the welcome pager.
///
/// Strategy: record-if-missing. On first run the snapshots land next to the
/// test file; subsequent runs verify pixel parity. Set the environment
/// variable `SNAPSHOT_TESTING_RECORD=all` when you intentionally re-record.
@MainActor
final class WelcomeViewSnapshotTests: XCTestCase {

    override func invokeTest() {
        withSnapshotTesting(record: .missing) {
            super.invokeTest()
        }
    }

    func test_welcomeFirstPage_light() {
        let state = WelcomeStateMachine()
        let view = WelcomeView(state: state)
            .environment(\.colorScheme, .light)
            .frame(width: 390, height: 844)

        assertSnapshot(
            of: UIHostingController(rootView: view),
            as: .image(on: .iPhone13)
        )
    }

    func test_welcomeLastPage_light() {
        let state = WelcomeStateMachine()
        state.jump(to: state.totalPages - 1)
        let view = WelcomeView(state: state)
            .environment(\.colorScheme, .light)
            .frame(width: 390, height: 844)

        assertSnapshot(
            of: UIHostingController(rootView: view),
            as: .image(on: .iPhone13)
        )
    }

    func test_welcomeFirstPage_dark() {
        let state = WelcomeStateMachine()
        let view = WelcomeView(state: state)
            .environment(\.colorScheme, .dark)
            .frame(width: 390, height: 844)

        assertSnapshot(
            of: UIHostingController(rootView: view),
            as: .image(on: .iPhone13)
        )
    }
}

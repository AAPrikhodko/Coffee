import XCTest
@testable import Coffee

final class FeedMembershipTests: XCTestCase {

    private func make(persistent: Bool = true, loaded: Bool = true, member: Bool, sharing: Bool) -> FeedMembership {
        .make(isPersistent: persistent, hasLoaded: loaded, isMember: member, isSharing: sharing)
    }

    func test_eachReasonIsToldApart() {
        XCTAssertEqual(make(member: true, sharing: true), .sharing)
        XCTAssertEqual(make(member: true, sharing: false), .paused)
        XCTAssertEqual(make(member: false, sharing: false), .notMember)
        XCTAssertEqual(make(persistent: false, member: false, sharing: false), .guest)
    }

    func test_nothingIsClaimedBeforeTheServerAnswers() {
        XCTAssertFalse(make(loaded: false, member: false, sharing: false).isOff)
        XCTAssertTrue(make(persistent: false, loaded: false, member: false, sharing: false).isOff)
    }

    func test_everythingButSharingIsOff() {
        XCTAssertFalse(FeedMembership.sharing.isOff)
        for state in [FeedMembership.paused, .notMember, .guest] { XCTAssertTrue(state.isOff) }
    }
}

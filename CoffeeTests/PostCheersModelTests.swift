import XCTest
@testable import Coffee

/// C142 — cheering a post and seeing who cheered yours.
@MainActor
final class PostCheersModelTests: XCTestCase {

    private func post(author: String = "alice", cheers: Int = 2) -> FeedPost {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        return FeedPost(
            id: "\(author)_r1",
            author: .init(userID: author, displayName: "Alice C.", avatarURL: nil, countryCode: "GE"),
            drinkTypeID: "flatWhite",
            customDrink: nil,
            drinkSizeID: nil,
            price: nil,
            rating: nil,
            review: nil,
            place: .init(name: "Fabrika", cityName: "Tbilisi", countryCode: "GE", mapItemID: nil, placeTypeID: nil),
            photoURLs: [],
            drankAt: date,
            createdAt: date,
            cheersCount: cheers,
            status: .visible
        )
    }

    private func profile(_ id: String) -> CommunityProfile {
        CommunityProfile(
            userID: id, displayName: "\(id.capitalized) B.", avatarURL: nil,
            countryCode: "DE", achievementIDs: [], joinedAt: .now
        )
    }

    func testAMemberCheersAndTakesItBack() async {
        let service = FeedServiceMock()
        let model = PostCheersModel(post: post(), userID: "bob", service: service, viewer: { .member })
        await model.load()
        XCTAssertFalse(model.hasCheered)

        let first = await model.tap()
        XCTAssertEqual(first, .toggled)
        XCTAssertTrue(model.hasCheered)
        XCTAssertEqual(model.count, 3)
        let stored = try? await service.hasCheered("alice_r1", userID: "bob")
        XCTAssertEqual(stored, true)

        await model.tap()
        XCTAssertFalse(model.hasCheered)
        XCTAssertEqual(model.count, 2)
        let removed = try? await service.hasCheered("alice_r1", userID: "bob")
        XCTAssertEqual(removed, false)
    }

    func testAnEarlierCheerIsRemembered() async throws {
        let service = FeedServiceMock()
        try await service.cheer("alice_r1", userID: "bob")
        let model = PostCheersModel(post: post(), userID: "bob", service: service, viewer: { .member })
        await model.load()
        XCTAssertTrue(model.hasCheered)
    }

    func testAFailedCheerRollsBack() async {
        let service = FeedServiceMock()
        service.failNextCheer = true
        let model = PostCheersModel(post: post(), userID: "bob", service: service, viewer: { .member })
        await model.load()
        await model.tap()
        XCTAssertFalse(model.hasCheered)
        XCTAssertEqual(model.count, 2)
        XCTAssertTrue(model.failed)
    }

    func testNonMembersAndGuestsAreSentToJoin() async {
        let service = FeedServiceMock()
        let notMember = PostCheersModel(post: post(), userID: "bob", service: service, viewer: { .notMember })
        let joinOutcome = await notMember.tap()
        XCTAssertEqual(joinOutcome, .needsMembership)
        XCTAssertFalse(notMember.hasCheered)

        let guest = PostCheersModel(post: post(), userID: "guest", service: service, viewer: { .guest })
        let accountOutcome = await guest.tap()
        XCTAssertEqual(accountOutcome, .needsAccount)
        XCTAssertEqual(guest.count, 2)
    }

    func testTheAuthorSeesWhoCheeredAndCannotCheer() async {
        let service = FeedServiceMock()
        service.cheererProfiles = ["alice_r1": [profile("bob"), profile("carol")]]
        let model = PostCheersModel(post: post(), userID: "alice", service: service, viewer: { .member })
        XCTAssertTrue(model.isMine)
        await model.load()
        XCTAssertEqual(model.cheerers.map(\.userID), ["bob", "carol"])
        let outcome = await model.tap()
        XCTAssertEqual(outcome, .ignored)
        XCTAssertEqual(model.count, 2)
    }

    func testRowsCarryTheCheersCount() {
        let p = FeedPostPresentation.make(
            post: post(cheers: 5), catalogs: .preview, baseCurrencyCode: nil, fxSnapshot: nil
        )
        XCTAssertEqual(p.rowContent.cheersCount, 5)
    }
}

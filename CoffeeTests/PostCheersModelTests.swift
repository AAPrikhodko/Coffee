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

    /// 2026-12-16: the button works before the read lands.
    func testATapBeforeTheReadSaves() async throws {
        let service = FeedServiceMock()
        let model = PostCheersModel(post: post(), userID: "bob", service: service, viewer: { .member })
        let outcome = await model.tap()
        XCTAssertEqual(outcome, .toggled)
        XCTAssertTrue(model.hasCheered)
        XCTAssertEqual(model.count, 3)
        let stored = try await service.hasCheered("alice_r1", userID: "bob")
        XCTAssertTrue(stored)
    }

    /// Saved earlier, tapped before the read: the cup stays saved and
    /// is not counted twice.
    func testATapBeforeTheReadKeepsAnEarlierSave() async throws {
        let service = FeedServiceMock()
        try await service.cheer("alice_r1", userID: "bob")
        let model = PostCheersModel(post: post(cheers: 3), userID: "bob", service: service, viewer: { .member })
        let outcome = await model.tap()
        XCTAssertEqual(outcome, .toggled)
        XCTAssertTrue(model.hasCheered)
        XCTAssertEqual(model.count, 3)
        let stored = try await service.hasCheered("alice_r1", userID: "bob")
        XCTAssertTrue(stored)
    }

    /// C146: a saved cup is logged; taking it back is not.
    func testACheerIsLogged() async {
        let analytics = AnalyticsServiceMock()
        let model = PostCheersModel(post: post(), userID: "bob", service: FeedServiceMock(), analytics: analytics, viewer: { .member })
        await model.load()
        await model.tap()
        await model.tap()
        XCTAssertEqual(analytics.events.map(\.name), ["cheers_given"])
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

/// Home's Cheers window → your cheered posts (2026-12-15).
@MainActor
final class MyCheersViewModelTests: XCTestCase {

    private func post(_ id: String, author: String, cheers: Int, minutes: Double) -> FeedPost {
        let date = Date(timeIntervalSince1970: 1_800_000_000 + minutes * 60)
        return FeedPost(
            id: id,
            author: .init(userID: author, displayName: "A B.", avatarURL: nil, countryCode: nil),
            drinkTypeID: "latte", customDrink: nil, drinkSizeID: nil, price: nil, rating: nil, review: nil,
            place: .init(name: nil, cityName: nil, countryCode: nil, mapItemID: nil, placeTypeID: nil),
            photoURLs: [], drankAt: date, createdAt: date, cheersCount: cheers, status: .visible
        )
    }

    func testListsMySavedPostsNewestSaveFirst() async throws {
        let service = FeedServiceMock(posts: [
            post("a1", author: "alice", cheers: 2, minutes: 1),
            post("a3", author: "alice", cheers: 5, minutes: 3),
            post("b1", author: "bob", cheers: 9, minutes: 4),
        ])
        try await service.cheer("a1", userID: "carol")
        try await service.cheer("b1", userID: "carol")
        try await service.cheer("a3", userID: "dave")
        let model = MyCheersViewModel(service: service, userID: "carol")
        await model.load()
        XCTAssertTrue(model.hasLoaded)
        XCTAssertEqual(model.posts.map(\.id), ["b1", "a1"])
        try await service.removeCheer("b1", userID: "carol")
        await model.load()
        XCTAssertEqual(model.posts.map(\.id), ["a1"])
    }

    /// 2026-12-16: a saved post that left the feed stays as a line
    /// saying so, until it is taken off the list.
    func testAPostThatLeftTheFeedStaysAsAnEmptyLine() async throws {
        let service = FeedServiceMock(posts: [post("a1", author: "alice", cheers: 1, minutes: 1)])
        try await service.cheer("a1", userID: "carol")
        try await service.cheer("gone", userID: "carol")
        let model = MyCheersViewModel(service: service, userID: "carol")
        await model.load()
        XCTAssertFalse(model.failed)
        XCTAssertEqual(model.entries.map(\.id), ["gone", "a1"])
        XCTAssertNil(model.entries.first?.post)
        XCTAssertEqual(model.posts.map(\.id), ["a1"])

        let gone = try XCTUnwrap(model.entries.first)
        await model.forget(gone)
        await model.load()
        XCTAssertEqual(model.entries.map(\.id), ["a1"])
    }
}

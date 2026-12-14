import XCTest
import FirebaseFirestore
@testable import Coffee

/// C137 — community domain, Firestore mapping and the in-memory mocks.
final class CommunityTests: XCTestCase {

    // MARK: - Display name

    func testDisplayNameIsFirstNameAndLastInitial() {
        XCTAssertEqual(CommunityDisplayName.make(firstName: " Andrei ", lastName: "prikhodko"), "Andrei P.")
        XCTAssertEqual(CommunityDisplayName.make(firstName: "Андрей", lastName: "Приходько"), "Андрей П.")
        XCTAssertEqual(CommunityDisplayName.make(firstName: "Andrei", lastName: nil), "Andrei")
        XCTAssertEqual(CommunityDisplayName.make(firstName: "Andrei", lastName: "  "), "Andrei")
    }

    func testDisplayNameNeedsARealFirstName() {
        XCTAssertNil(CommunityDisplayName.make(firstName: "", lastName: "P"))
        XCTAssertNil(CommunityDisplayName.make(firstName: UserProfile.guestPlaceholderName, lastName: nil))
    }

    func testDisplayNameFitsTheRulesLimit() {
        let name = CommunityDisplayName.make(firstName: String(repeating: "a", count: 100), lastName: "Smith")
        XCTAssertEqual(name?.count, CommunityDisplayName.maxLength)
        XCTAssertEqual(name?.hasSuffix(" S."), true)
    }

    // MARK: - Feed post

    func testPostIsLiveForFifteenMinutes() {
        let created = Date(timeIntervalSince1970: 2_000_000)
        let post = makePost(id: "p1", createdAt: created)
        XCTAssertTrue(post.isLive(now: created.addingTimeInterval(14 * 60)))
        XCTAssertFalse(post.isLive(now: created.addingTimeInterval(16 * 60)))
    }

    func testReportDocumentIDsMatchTheRules() {
        XCTAssertEqual(
            CommunityReportTarget.post(id: "p1", authorID: "alice").reportDocumentID(reporterID: "bob"),
            "post_p1_bob"
        )
        let profile = CommunityReportTarget.profile(userID: "alice")
        XCTAssertEqual(profile.reportDocumentID(reporterID: "bob"), "profile_alice_bob")
        XCTAssertEqual(profile.authorID, "alice")
        XCTAssertEqual(
            CommunityReportReason.allCases.map(\.rawValue),
            ["spam", "offensive", "sexual", "violence", "notCoffee", "other"]
        )
    }

    // MARK: - Mapper

    private let mapper = CommunityFirestoreMapper()

    func testJoinPayloadHasOnlyClientFields() {
        let request = CommunityJoinRequest(
            userID: "alice",
            displayName: "Alice C.",
            avatarURL: URL(string: "https://example.com/a.jpg"),
            countryCode: "GE",
            achievementIDs: ["newcomer"]
        )
        let payload = mapper.encodeJoin(request)
        XCTAssertEqual(
            Set(payload.keys),
            ["displayName", "avatarURL", "countryCode", "achievementIDs", "joinedAt", "updatedAt"]
        )
        XCTAssertEqual(payload["displayName"] as? String, "Alice C.")
        XCTAssertTrue(payload["joinedAt"] is FieldValue)

        let withoutAvatar = CommunityJoinRequest(
            userID: "alice", displayName: "Alice C.", avatarURL: nil,
            countryCode: "GE", achievementIDs: []
        )
        XCTAssertNil(mapper.encodeJoin(withoutAvatar)["avatarURL"])
    }

    func testReportPayload() {
        let payload = mapper.encodeReport(.post(id: "p1", authorID: "alice"), reason: .notCoffee, reporterID: "bob")
        XCTAssertEqual(payload["reporterID"] as? String, "bob")
        XCTAssertEqual(payload["targetType"] as? String, "post")
        XCTAssertEqual(payload["targetID"] as? String, "p1")
        XCTAssertEqual(payload["authorID"] as? String, "alice")
        XCTAssertEqual(payload["reason"] as? String, "notCoffee")
    }

    func testDecodeProfileWithServerStats() throws {
        let profile = try mapper.decodeProfile([
            "displayName": "Alice C.",
            "countryCode": "GE",
            "achievementIDs": ["newcomer"],
            "joinedAt": Timestamp(seconds: 50, nanoseconds: 0),
            "updatedAt": Timestamp(seconds: 100, nanoseconds: 0),
            "stats": ["cups": 12, "countries": 3, "cities": 5, "places": 9],
            "postingSuspended": true,
        ], documentID: "alice")
        XCTAssertEqual(profile.userID, "alice")
        XCTAssertEqual(profile.displayName, "Alice C.")
        XCTAssertNil(profile.avatarURL)
        XCTAssertEqual(profile.stats, .init(cups: 12, countries: 3, cities: 5, places: 9))
        XCTAssertTrue(profile.postingSuspended)
        XCTAssertEqual(profile.joinedAt, Date(timeIntervalSince1970: 50))
    }

    func testDecodeProfileWithoutServerFieldsDefaults() throws {
        let profile = try mapper.decodeProfile([
            "displayName": "Alice",
            "joinedAt": Timestamp(seconds: 1, nanoseconds: 0),
        ], documentID: "alice")
        XCTAssertEqual(profile.stats, .zero)
        XCTAssertFalse(profile.postingSuspended)
        XCTAssertEqual(profile.achievementIDs, [])
    }

    func testDecodeFullPost() throws {
        let post = try mapper.decodePost([
            "authorID": "alice",
            "authorDisplayName": "Alice C.",
            "authorAvatarURL": "https://example.com/a.jpg",
            "authorCountryCode": "GE",
            "drinkTypeID": "custom-1",
            "drinkName": "Matcha latte",
            "drinkEmoji": "🍵",
            "drinkSizeID": "medium",
            "priceAmount": "9.50",
            "priceCurrency": "gel",
            "rating": 4,
            "review": "Great",
            "place": [
                "name": "Fabrika",
                "cityName": "Tbilisi",
                "countryCode": "GE",
                "mapItemID": "I123",
                "placeTypeID": "cafe",
            ],
            "photoURLs": ["https://example.com/p1.jpg", ""],
            "drankAt": Timestamp(seconds: 90, nanoseconds: 0),
            "createdAt": Timestamp(seconds: 100, nanoseconds: 0),
            "cheersCount": 3,
            "status": "visible",
        ], documentID: "p1")

        XCTAssertEqual(post.id, "p1")
        XCTAssertEqual(post.author.displayName, "Alice C.")
        XCTAssertEqual(post.author.countryCode, "GE")
        XCTAssertEqual(post.customDrink, .init(name: "Matcha latte", emoji: "🍵"))
        XCTAssertEqual(post.price, Money(amount: Decimal(string: "9.50")!, currencyCode: "GEL"))
        XCTAssertEqual(post.place.mapItemID, "I123")
        XCTAssertEqual(post.photoURLs.count, 1)
        XCTAssertEqual(post.drankAt, Date(timeIntervalSince1970: 90))
        XCTAssertEqual(post.cheersCount, 3)
        XCTAssertEqual(post.status, .visible)
    }

    func testDecodeMinimalPostHidesPriceAndPhotos() throws {
        let post = try mapper.decodePost([
            "authorID": "alice",
            "authorDisplayName": "Alice",
            "drinkTypeID": "latte",
            "createdAt": Timestamp(seconds: 100, nanoseconds: 0),
            "status": "visible",
        ], documentID: "p1")
        XCTAssertNil(post.price)
        XCTAssertNil(post.customDrink)
        XCTAssertEqual(post.photoURLs, [])
        XCTAssertEqual(post.drankAt, post.createdAt)
        XCTAssertEqual(post.cheersCount, 0)
    }

    func testDecodePostRejectsUnknownStatus() {
        XCTAssertThrowsError(try mapper.decodePost([
            "authorID": "alice",
            "authorDisplayName": "Alice",
            "drinkTypeID": "latte",
            "createdAt": Timestamp(seconds: 100, nanoseconds: 0),
            "status": "deleted",
        ], documentID: "p1"))
    }

    // MARK: - Community mock

    func testGuestsCannotJoin() async throws {
        let service = CommunityServiceMock()
        service.guestUserIDs = ["guest"]
        do {
            try await service.join(joinRequest(userID: "guest"))
            XCTFail("expected accountRequired")
        } catch {
            XCTAssertEqual(error as? CommunityError, .accountRequired)
        }
    }

    func testUpdateDetailsFollowsThePrivateProfile() async throws {
        let service = CommunityServiceMock()
        try await service.join(joinRequest(userID: "alice", displayName: "Alice C."))
        try await service.updateDetails(
            for: "alice", displayName: "Alice K.", avatarURL: nil,
            countryCode: "IT", achievementIDs: ["traveler"]
        )
        let profile = try await service.loadProfile(for: "alice")
        XCTAssertEqual(profile?.displayName, "Alice K.")
        XCTAssertEqual(profile?.countryCode, "IT")
        XCTAssertEqual(profile?.achievementIDs, ["traveler"])
    }

    func testLeaveClearsProfileAndStream() async throws {
        let service = CommunityServiceMock()
        let profile = try await service.join(joinRequest(userID: "alice"))
        var iterator = service.profileStream(for: "alice").makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first??.userID, "alice")

        try await service.leave(profile)
        let afterLeave = await iterator.next()
        XCTAssertEqual(afterLeave, .some(nil))
    }

    func testReportOncePerTarget() async throws {
        let service = CommunityServiceMock()
        let target = CommunityReportTarget.post(id: "p1", authorID: "alice")
        try await service.report(target, reason: .spam, by: "bob")
        do {
            try await service.report(target, reason: .other, by: "bob")
            XCTFail("expected alreadyReported")
        } catch {
            XCTAssertEqual(error as? CommunityError, .alreadyReported)
        }
        XCTAssertEqual(service.reportIDs, ["post_p1_bob"])
    }

    func testBlocksStream() async throws {
        let service = CommunityServiceMock()
        var iterator = service.blockedUserIDsStream(for: "bob").makeAsyncIterator()
        let initial = await iterator.next()
        XCTAssertEqual(initial, [])
        try await service.block("alice", by: "bob")
        let blocked = await iterator.next()
        XCTAssertEqual(blocked, ["alice"])
    }

    // MARK: - Feed mock

    func testFeedPagesNewestFirstAndSkipsHidden() async throws {
        let base = Date(timeIntervalSince1970: 1_000)
        let feed = FeedServiceMock(posts: [
            makePost(id: "a", createdAt: base),
            makePost(id: "b", createdAt: base.addingTimeInterval(10)),
            makePost(id: "c", createdAt: base.addingTimeInterval(20)),
            makePost(id: "h", createdAt: base.addingTimeInterval(30), status: .hidden),
        ])
        let first = try await feed.page(after: nil, limit: 2)
        XCTAssertEqual(first.posts.map(\.id), ["c", "b"])
        let second = try await feed.page(after: first.nextCursor, limit: 2)
        XCTAssertEqual(second.posts.map(\.id), ["a"])
        XCTAssertNil(second.nextCursor)
    }

    func testLatestStreamReceivesPublishedPosts() async throws {
        let base = Date(timeIntervalSince1970: 1_000)
        let feed = FeedServiceMock(posts: [makePost(id: "a", createdAt: base)])
        var iterator = feed.latestPostsStream(limit: 3).makeAsyncIterator()
        let initial = await iterator.next()
        XCTAssertEqual(initial?.map(\.id), ["a"])
        feed.publish(makePost(id: "b", createdAt: base.addingTimeInterval(5)))
        let updated = await iterator.next()
        XCTAssertEqual(updated?.map(\.id), ["b", "a"])
    }

    func testCheerToggle() async throws {
        let feed = FeedServiceMock()
        try await feed.cheer("p1", userID: "bob")
        let cheered = try await feed.hasCheered("p1", userID: "bob")
        XCTAssertTrue(cheered)
        try await feed.removeCheer("p1", userID: "bob")
        let removed = try await feed.hasCheered("p1", userID: "bob")
        XCTAssertFalse(removed)
    }

    // MARK: - Fixtures

    private func joinRequest(userID: String, displayName: String = "Alice C.") -> CommunityJoinRequest {
        CommunityJoinRequest(
            userID: userID,
            displayName: displayName,
            avatarURL: nil,
            countryCode: "GE",
            achievementIDs: []
        )
    }

    private func makePost(id: String, createdAt: Date, status: FeedPost.Status = .visible) -> FeedPost {
        FeedPost(
            id: id,
            author: .init(userID: "alice", displayName: "Alice C.", avatarURL: nil, countryCode: "GE"),
            drinkTypeID: "latte",
            drinkSizeID: nil,
            price: nil,
            rating: nil,
            review: nil,
            place: .init(name: nil, cityName: "Tbilisi", countryCode: "GE", mapItemID: nil, placeTypeID: nil),
            photoURLs: [],
            drankAt: createdAt,
            createdAt: createdAt,
            cheersCount: 0,
            status: status
        )
    }
}

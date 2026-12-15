import XCTest
@testable import Coffee

/// C144: "Report" and "Hide author".
@MainActor
final class CommunityModerationTests: XCTestCase {

    private func karina() -> CommunityProfile {
        CommunityProfile(
            userID: "karina", displayName: "Karina", avatarURL: nil, countryCode: "AU",
            achievementIDs: [], joinedAt: Date(timeIntervalSince1970: 0),
            stats: .init(cups: 1, countries: 1, cities: 1, places: 1, cheers: 0)
        )
    }

    func testReportOnceThenAlreadySent() async {
        let service = CommunityServiceMock()
        let moderation = CommunityModeration(userID: "me", service: service)
        let target = CommunityReportTarget.post(id: "p1", authorID: "karina")
        let first = await moderation.report(target, reason: .spam)
        let second = await moderation.report(target, reason: .other)
        XCTAssertEqual(first, .sent)
        XCTAssertEqual(second, .alreadySent)
        XCTAssertEqual(service.reportIDs, ["post_p1_me"])
    }

    func testNoReportOrHideOnYourself() async {
        let moderation = CommunityModeration(userID: "me", service: CommunityServiceMock())
        let result = await moderation.report(.profile(userID: "me"), reason: .spam)
        let hidden = await moderation.hide("me")
        XCTAssertEqual(result, .failed)
        XCTAssertFalse(hidden)
        XCTAssertFalse(moderation.canModerate(authorID: "me"))
    }

    func testFailedReport() async {
        let service = CommunityServiceMock()
        service.failure = .networkUnavailable
        let moderation = CommunityModeration(userID: "me", service: service)
        let result = await moderation.report(.post(id: "p1", authorID: "karina"), reason: .spam)
        XCTAssertEqual(result, .failed)
    }

    func testHideAndShowAgain() async {
        let service = CommunityServiceMock(seeded: [karina()])
        let moderation = CommunityModeration(userID: "me", service: service)
        let hidden = await moderation.hide("karina")
        XCTAssertTrue(hidden)
        XCTAssertEqual(moderation.hiddenAuthorIDs, ["karina"])
        let authors = await moderation.hiddenAuthors()
        XCTAssertEqual(authors.map(\.profile?.displayName), ["Karina"])
        let shown = await moderation.unhide("karina")
        XCTAssertTrue(shown)
        XCTAssertTrue(moderation.hiddenAuthorIDs.isEmpty)
    }

    func testFailedHideIsUndone() async {
        let service = CommunityServiceMock()
        service.failure = .networkUnavailable
        let moderation = CommunityModeration(userID: "me", service: service)
        let hidden = await moderation.hide("karina")
        XCTAssertFalse(hidden)
        XCTAssertTrue(moderation.hiddenAuthorIDs.isEmpty)
    }

    func testFollowPicksUpTheSavedList() async throws {
        let service = CommunityServiceMock()
        try await service.block("karina", by: "me")
        let moderation = CommunityModeration(userID: "me", service: service)
        let task = Task { await moderation.follow() }
        for _ in 0..<50 where moderation.hiddenAuthorIDs.isEmpty { await Task.yield() }
        task.cancel()
        XCTAssertEqual(moderation.hiddenAuthorIDs, ["karina"])
    }

    func testPostPresentationKnowsItsAuthor() {
        let post = FeedPost(
            id: "p1", author: .init(userID: "karina", displayName: "Karina", avatarURL: nil, countryCode: "AU"),
            drinkTypeID: "latte", customDrink: nil, drinkSizeID: nil, price: nil, rating: nil, review: nil,
            place: .init(name: nil, cityName: "Paris", countryCode: "FR", mapItemID: nil, placeTypeID: nil),
            photoURLs: [], drankAt: .now, createdAt: .now, cheersCount: 0, status: .visible
        )
        let p = FeedPostPresentation.make(post: post, catalogs: .preview, baseCurrencyCode: nil, fxSnapshot: nil)
        XCTAssertEqual(p.authorID, "karina")
        XCTAssertEqual(p.postID, "p1")
    }
}

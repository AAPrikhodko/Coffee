import XCTest
@testable import Coffee

/// C141 — Home's live card, "All posts" and post presentation.
@MainActor
final class CommunityFeedTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let en = Locale(identifier: "en_US")

    private func post(
        _ id: String,
        minutes: Double,
        status: FeedPost.Status = .visible,
        rating: Int? = nil,
        price: Money? = nil,
        customDrink: FeedPost.CustomDrink? = nil,
        country: String? = "GE",
        author: String = "alice"
    ) -> FeedPost {
        let date = t0.addingTimeInterval(minutes * 60)
        return FeedPost(
            id: id,
            author: .init(userID: author, displayName: "Alice Cooper", avatarURL: nil, countryCode: country),
            drinkTypeID: "flatWhite",
            customDrink: customDrink,
            drinkSizeID: "ml250",
            price: price,
            rating: rating,
            review: nil,
            place: .init(name: "Fabrika", cityName: "Tbilisi", countryCode: "GE", mapItemID: "m1", placeTypeID: "cafe"),
            photoURLs: [],
            drankAt: date,
            createdAt: date,
            cheersCount: 0,
            status: status
        )
    }

    private func ids(_ posts: [FeedPost]) -> [String] { posts.map(\.id) }

    // MARK: - Live card

    func testFirstSnapshotShowsAtOnce() {
        let feed = LiveFeedViewModel(service: FeedServiceMock())
        feed.receive([post("c", minutes: 3), post("b", minutes: 2), post("a", minutes: 1)])
        XCTAssertTrue(feed.hasLoaded)
        XCTAssertEqual(ids(feed.posts), ["c", "b", "a"])
        XCTAssertTrue(feed.pending.isEmpty)
    }

    func testABurstIsRevealedOneAtATimeOldestFirst() {
        let feed = LiveFeedViewModel(service: FeedServiceMock())
        feed.receive([post("c", minutes: 3), post("b", minutes: 2), post("a", minutes: 1)])
        feed.receive([post("e", minutes: 5), post("d", minutes: 4), post("c", minutes: 3)])
        XCTAssertEqual(ids(feed.posts), ["c", "b", "a"], "nothing jumps in by itself")
        XCTAssertEqual(ids(feed.pending), ["d", "e"])

        XCTAssertTrue(feed.revealNext())
        XCTAssertEqual(ids(feed.posts), ["d", "c", "b"])
        XCTAssertTrue(feed.revealNext())
        XCTAssertEqual(ids(feed.posts), ["e", "d", "c"])
        XCTAssertFalse(feed.revealNext())
    }

    func testAnEditReplacesThePostInPlace() {
        let feed = LiveFeedViewModel(service: FeedServiceMock())
        feed.receive([post("b", minutes: 2), post("a", minutes: 1)])
        feed.receive([post("b", minutes: 2, rating: 5), post("a", minutes: 1)])
        XCTAssertEqual(feed.posts.first?.rating, 5)
        XCTAssertTrue(feed.pending.isEmpty)
    }

    func testATakenDownPostLeavesAndAnOlderOneFillsTheGap() {
        let feed = LiveFeedViewModel(service: FeedServiceMock())
        feed.receive([post("c", minutes: 3), post("b", minutes: 2), post("a", minutes: 1)])
        feed.receive([post("c", minutes: 3), post("a", minutes: 1), post("z", minutes: 0)])
        XCTAssertEqual(ids(feed.posts), ["c", "a", "z"])
    }

    /// C144: a hidden author's post gives its place to the next one.
    func testHiddenAuthorsAreSkippedAndTheNextPostsFillIn() {
        let feed = LiveFeedViewModel(service: FeedServiceMock())
        feed.hiddenAuthorIDs = ["bob"]
        feed.receive([
            post("d", minutes: 4, author: "bob"), post("c", minutes: 3),
            post("b", minutes: 2), post("a", minutes: 1),
        ])
        XCTAssertEqual(ids(feed.posts), ["c", "b", "a"])
    }

    func testHidingLaterRefillsAtOnceAndShowingBringsItBack() {
        let feed = LiveFeedViewModel(service: FeedServiceMock())
        feed.receive([
            post("d", minutes: 4), post("c", minutes: 3, author: "bob"),
            post("b", minutes: 2), post("a", minutes: 1),
        ])
        XCTAssertEqual(ids(feed.posts), ["d", "c", "b"])
        feed.hiddenAuthorIDs = ["bob"]
        XCTAssertEqual(ids(feed.posts), ["d", "b", "a"])
        feed.hiddenAuthorIDs = []
        XCTAssertEqual(ids(feed.posts), ["d", "c", "b"])
    }

    func testPushedOutPostsStayUntilTheirReveal() {
        let feed = LiveFeedViewModel(service: FeedServiceMock())
        feed.receive([post("c", minutes: 3), post("b", minutes: 2), post("a", minutes: 1)])
        feed.receive([post("f", minutes: 6), post("e", minutes: 5), post("d", minutes: 4)])
        XCTAssertEqual(ids(feed.posts), ["c", "b", "a"])
        feed.revealNext()
        feed.revealNext()
        feed.revealNext()
        XCTAssertEqual(ids(feed.posts), ["f", "e", "d"])
    }

    func testLiveOnlyWhileTheNewestPostIsFresh() {
        let feed = LiveFeedViewModel(service: FeedServiceMock())
        XCTAssertFalse(feed.isLive(now: t0))
        feed.receive([post("a", minutes: 0)])
        XCTAssertTrue(feed.isLive(now: t0.addingTimeInterval(14 * 60)))
        XCTAssertFalse(feed.isLive(now: t0.addingTimeInterval(16 * 60)))
    }

    func testObserveRevealsNewPostsFromTheStream() async {
        let service = FeedServiceMock(posts: [post("a", minutes: 1)])
        let feed = LiveFeedViewModel(service: service, revealInterval: .zero, sleep: { _ in })
        let task = Task { await feed.observe() }
        for _ in 0..<100 where !feed.hasLoaded { await Task.yield() }
        service.publish(post("b", minutes: 2))
        for _ in 0..<100 where feed.posts.first?.id != "b" { await Task.yield() }
        XCTAssertEqual(ids(feed.posts), ["b", "a"])
        task.cancel()
    }

    // MARK: - All posts

    func testPagingLoadsThirtyAtATimeWithoutDuplicates() async {
        let posts = (0..<45).map { post("p\($0)", minutes: Double($0)) }
        let list = FeedListViewModel(service: FeedServiceMock(posts: posts))
        await list.loadFirstPage()
        XCTAssertEqual(list.posts.count, 30)
        XCTAssertTrue(list.hasMore)

        await list.loadMoreIfNeeded(after: list.posts[5])
        XCTAssertEqual(list.posts.count, 30, "only near the end")

        await list.loadMoreIfNeeded(after: list.posts[28])
        XCTAssertEqual(list.posts.count, 45)
        XCTAssertEqual(Set(list.posts.map(\.id)).count, 45)
        XCTAssertFalse(list.hasMore)
    }

    func testNewPostsAreCountedNotInserted() async {
        let service = FeedServiceMock(posts: [post("a", minutes: 1)])
        let list = FeedListViewModel(service: service)
        await list.loadFirstPage()
        let task = Task { await list.observeNewPosts() }
        await Task.yield()

        service.publish(post("b", minutes: 2))
        service.publish(post("c", minutes: 3))
        for _ in 0..<100 where list.newPostsCount < 2 { await Task.yield() }
        XCTAssertEqual(list.newPostsCount, 2)
        XCTAssertEqual(ids(list.posts), ["a"])

        await list.showNewPosts()
        XCTAssertEqual(ids(list.posts), ["c", "b", "a"])
        XCTAssertEqual(list.newPostsCount, 0)
        task.cancel()
    }

    func testAnEmptyListFillsItselfWhenTheFirstPostArrives() async {
        let service = FeedServiceMock()
        let list = FeedListViewModel(service: service)
        await list.loadFirstPage()
        XCTAssertTrue(list.posts.isEmpty)
        let task = Task { await list.observeNewPosts() }
        await Task.yield()
        service.publish(post("a", minutes: 1))
        for _ in 0..<200 where list.posts.isEmpty { await Task.yield() }
        XCTAssertEqual(ids(list.posts), ["a"])
        task.cancel()
    }

    // MARK: - Presentation

    func testPresentationOfAPost() {
        let snapshot = FXSnapshot(
            date: t0, base: "EUR", fetchedAt: t0, source: "test",
            rates: ["EUR": 1, "GEL": Decimal(string: "3.0")!]
        )
        let p = FeedPostPresentation.make(
            post: post("a", minutes: 0, rating: 4, price: Money(amount: Decimal(string: "6")!, currencyCode: "GEL")),
            catalogs: .preview,
            baseCurrencyCode: "EUR",
            fxSnapshot: snapshot,
            now: t0.addingTimeInterval(5 * 60),
            locale: en
        )
        XCTAssertEqual(p.authorTitle, "Alice Cooper 🇬🇪")
        XCTAssertEqual(p.initials, "AC")
        XCTAssertTrue(p.summary.hasSuffix(" · Fabrika, Tbilisi"), p.summary)
        XCTAssertNotNil(p.sizeName)
        XCTAssertEqual(p.rating, 4)
        XCTAssertNotNil(p.priceText)
        XCTAssertTrue(p.convertedPriceText?.hasPrefix("≈ ") ?? false)
        XCTAssertTrue(p.convertedPriceText?.contains("2") ?? false, p.convertedPriceText ?? "")
        XCTAssertEqual(p.placeTitle, "Fabrika")
        XCTAssertEqual(p.placeSubtitle, "Tbilisi, Georgia 🇬🇪")
        XCTAssertEqual(p.timeText, "5 min ago")
        XCTAssertEqual(p.shortTimeText, "5 min")
        XCTAssertEqual(p.rowContent.timeText, "5 min", "rows use the short form")
        XCTAssertEqual(p.mapsURL?.absoluteString, "https://maps.apple.com/?q=Fabrika,%20Tbilisi,%20Georgia")
        XCTAssertEqual(p.mapItemID, "m1")
    }

    /// 2026-12-15: the address is shared; a pin without a café still
    /// opens in Maps by it.
    func testAddressOpensMapsWhenThereIsNoCafe() {
        let base = post("a", minutes: 0)
        let pinOnly = FeedPost(
            id: base.id, author: base.author, drinkTypeID: base.drinkTypeID, customDrink: nil,
            drinkSizeID: nil, price: nil, rating: nil, review: nil,
            place: .init(name: nil, cityName: "Tbilisi", countryCode: "GE", mapItemID: nil, placeTypeID: "other",
                         address: "Rustaveli Ave 1, Tbilisi, Georgia"),
            photoURLs: [], drankAt: base.drankAt, createdAt: base.createdAt, cheersCount: 0, status: .visible
        )
        let p = FeedPostPresentation.make(post: pinOnly, catalogs: .preview, baseCurrencyCode: nil, fxSnapshot: nil)
        XCTAssertNil(p.placeTitle)
        XCTAssertEqual(p.placeAddress, "Rustaveli Ave 1, Tbilisi, Georgia")
        XCTAssertEqual(p.mapsURL?.absoluteString, "https://maps.apple.com/?q=Rustaveli%20Ave%201,%20Tbilisi,%20Georgia")
    }

    func testNoConversionInTheSameCurrencyOrWithoutARate() {
        let gel = Money(amount: 6, currencyCode: "GEL")
        let same = FeedPostPresentation.make(
            post: post("a", minutes: 0, price: gel), catalogs: .preview,
            baseCurrencyCode: "GEL", fxSnapshot: nil, now: t0, locale: en
        )
        XCTAssertNil(same.convertedPriceText)
        let noRate = FeedPostPresentation.make(
            post: post("a", minutes: 0, price: gel), catalogs: .preview,
            baseCurrencyCode: "EUR", fxSnapshot: nil, now: t0, locale: en
        )
        XCTAssertNil(noRate.convertedPriceText)
        let noPrice = FeedPostPresentation.make(
            post: post("a", minutes: 0), catalogs: .preview,
            baseCurrencyCode: "EUR", fxSnapshot: nil, now: t0, locale: en
        )
        XCTAssertNil(noPrice.priceText)
    }

    func testACustomDrinkShowsItsOwnName() {
        let p = FeedPostPresentation.make(
            post: post("a", minutes: 0, customDrink: .init(name: "Raf", emoji: "🥛")),
            catalogs: .preview, baseCurrencyCode: nil, fxSnapshot: nil, now: t0, locale: en
        )
        XCTAssertEqual(p.drinkName, "🥛 Raf")
    }

    func testTimeText() {
        XCTAssertEqual(FeedPostPresentation.timeText(for: t0, now: t0.addingTimeInterval(30), locale: en), "now")
        let older = FeedPostPresentation.timeText(for: t0, now: t0.addingTimeInterval(3 * 86_400), locale: en)
        XCTAssertFalse(older.contains("ago"), older)
    }

    func testTimeTextInHours() {
        XCTAssertEqual(FeedPostPresentation.timeText(for: t0, now: t0.addingTimeInterval(2 * 3600 + 120), locale: en), "2 h ago")
    }

    func testTheViewersOwnPostIsMarked() {
        let p = post("a", minutes: 0)
        let mine = FeedPostPresentation.make(
            post: p, catalogs: .preview, baseCurrencyCode: nil, fxSnapshot: nil,
            viewerID: p.author.userID, now: t0, locale: en
        )
        XCTAssertTrue(mine.isMine)
        XCTAssertTrue(mine.rowContent.isMine)
        let theirs = FeedPostPresentation.make(
            post: p, catalogs: .preview, baseCurrencyCode: nil, fxSnapshot: nil,
            viewerID: "someone-else", now: t0, locale: en
        )
        XCTAssertFalse(theirs.isMine)
        let guest = FeedPostPresentation.make(
            post: p, catalogs: .preview, baseCurrencyCode: nil, fxSnapshot: nil, now: t0, locale: en
        )
        XCTAssertFalse(guest.isMine)
    }
}
